"""ZebraMart local Snowpipe submission. Submission is not load confirmation."""
import argparse
import csv
import hashlib
import io
import json
import os
import re
import subprocess
import urllib.request
import uuid
from datetime import datetime, timezone
from getpass import getpass
from pathlib import Path

import yaml
from dotenv import load_dotenv

ROOT = Path(__file__).resolve().parent.parent
ENTITIES = ('CUSTOMERS', 'RESTAURANTS', 'FOOD_CATEGORIES', 'MENU_ITEMS', 'MENU_ITEM_PRICES')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--entity', required=True, type=str.upper, choices=ENTITIES)
    parser.add_argument('--file', required=True, type=Path)
    parser.add_argument('--dry-run', action='store_true')
    args = parser.parse_args()
    entity = args.entity
    config = yaml.safe_load((ROOT / 'config/entities.yaml').read_text(encoding='utf-8-sig'))['entities'][entity]
    settings = yaml.safe_load((ROOT / 'config/project_config.yaml').read_text(encoding='utf-8-sig'))
    directory = entity.lower() + '_delta'
    pipe = f'ZEBRA_DB.RAW.{entity}_SNOWPIPE'
    if config['stage_directory'] != directory or config['pipe'] != entity + '_SNOWPIPE':
        raise ValueError('Entity routing configuration mismatch')
    if settings['ingestion']['channel'] != 'INTERNAL_REST' or settings['ingestion']['stage'] != 'ZEBRA_DB.RAW.SNOWPIPE_STAGE':
        raise ValueError('Only the deployed internal stage is supported')
    path = args.file.resolve(strict=True)
    if not re.fullmatch(directory + r'_[A-Za-z0-9_-]+\.csv', path.name):
        raise ValueError('Filename does not match entity pattern')
    payload = path.read_bytes()
    reader = csv.reader(io.StringIO(payload.decode('utf-8-sig'), newline=''), strict=True)
    if next(reader, None) != config['columns']:
        raise ValueError('CSV header or column order mismatch')
    count = 0
    for row in reader:
        if len(row) != len(config['columns']):
            raise ValueError(f'Column count mismatch near CSV line {reader.line_num}')
        count += 1
    if not count:
        raise ValueError('CSV contains no data records')
    manifest = dict(entity=entity, channel='INTERNAL_REST', file_name=f'{directory}/{path.name}', pipe=pipe,
                    local_size_bytes=len(payload), local_sha256=hashlib.sha256(payload).hexdigest(),
                    expected_records=count, request_id=str(uuid.uuid4()), created_at=datetime.now(timezone.utc).isoformat(), status='VALIDATED')
    print(json.dumps(manifest, indent=2))
    if args.dry_run:
        print('DRY RUN: no upload, manifest write or API call')
        return
    load_dotenv(ROOT / '.env')
    account, user, role, key = (os.getenv(k, '').strip() for k in ('SNOWFLAKE_ACCOUNT','SNOWFLAKE_USER','SNOWFLAKE_ROLE','SNOWFLAKE_PRIVATE_KEY_FILE'))
    if not all((account,user,role,key)) or not Path(key).is_file():
        raise ValueError('Missing Snowflake settings or private key; check .env')
    if not re.fullmatch(r'[A-Za-z0-9_-]+', account):
        raise ValueError('Expected organization-account identifier')
    out = ROOT / 'manifests' / (manifest['request_id'] + '.json')
    out.parent.mkdir(exist_ok=True)
    def save(status):
        manifest['status'] = status
        out.write_text(json.dumps(manifest, indent=2), encoding='utf-8')
    env = os.environ.copy()
    env['PRIVATE_KEY_PASSPHRASE'] = getpass('RSA private key passphrase: ')
    conn = ['--temporary-connection','--account',account,'--user',user,'--private-key-file',key]
    def cli(command):
        result = subprocess.run(['snow', *command], env=env, capture_output=True, text=True, encoding='utf-8', errors='replace', timeout=180)
        if result.returncode:
            raise RuntimeError(f'Snowflake CLI failed (exit {result.returncode}); inspect locally without exposing credentials')
        return result.stdout
    save('VALIDATED')
    try:
        if path.read_bytes() != payload:
            raise ValueError('File changed after validation')
        uri = ('file://' + path.as_posix()).replace("'", "''")
        sql = f"PUT '{uri}' @ZEBRA_DB.RAW.SNOWPIPE_STAGE/{directory}/ AUTO_COMPRESS=FALSE OVERWRITE=FALSE;"
        result = cli(['sql', *conn, '--authenticator','SNOWFLAKE_JWT','--role',role,'--warehouse','ZEBRA_WH','--database','ZEBRA_DB','--schema','RAW','-q',sql])
        print(result)
        if not re.search(r'\bUPLOADED\b', result, re.I) or re.search(r'\bSKIPPED\b', result, re.I):
            raise RuntimeError('Fresh upload not confirmed; use a new filename or reconcile existing staged file')
        save('UPLOADED')
        jwt = cli(['connection','generate-jwt',*conn])
        tokens = re.findall(r'eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+', jwt)
        if len(tokens) != 1:
            raise RuntimeError('JWT generation could not be verified')
        url = f'https://{account.lower()}.snowflakecomputing.com/v1/data/pipes/{pipe}/insertFiles?requestId={manifest["request_id"]}'
        req = urllib.request.Request(url, data=json.dumps({'files':[{'path':path.name}]}).encode(), headers={'Authorization':'Bearer '+tokens[0], 'Content-Type':'application/json','Accept':'application/json'}, method='POST')
        save('SUBMISSION_PENDING')
        with urllib.request.urlopen(req, timeout=60) as response:
            body = json.loads(response.read())
            if body.get('responseCode') != 'SUCCESS':
                raise RuntimeError('REST submission success not confirmed')
            manifest['http_status'] = response.status
        save('SUBMITTED')
        print('Submission accepted; load not yet verified. Manifest:', out)
    except Exception:
        print('Stopped. Reconcile stage and pipe history before retrying. Manifest:', out)
        raise
    finally:
        env.pop('PRIVATE_KEY_PASSPHRASE', None)


if __name__ == '__main__':
    main()
