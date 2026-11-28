"""ZebraMart: reconcile one submitted manifest and optionally promote it.
Run one instance at a time. Never resubmits files or runs orchestration.
"""
import argparse
import json
import os
import re
import time
from pathlib import Path
from getpass import getpass
from datetime import datetime, timezone
import yaml
from dotenv import load_dotenv

ROOT = Path(__file__).resolve().parent.parent
ENTITIES = ('CUSTOMERS','RESTAURANTS','FOOD_CATEGORIES','MENU_ITEMS','MENU_ITEM_PRICES')


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--manifest', required=True, type=Path)
    p.add_argument('--promote', action='store_true', help='Allow database promotion and manifest update')
    args = p.parse_args()
    path = args.manifest.resolve(strict=True)
    m = json.loads(path.read_text(encoding='utf-8-sig'))
    e = m['entity']
    if e not in ENTITIES:
        raise ValueError('Invalid entity')
    directory = e.lower() + '_delta'
    name = m['file_name']
    if not re.fullmatch(directory + '/' + directory + r'_[A-Za-z0-9_-]+\.csv', name):
        raise ValueError('Invalid file path')
    base = name.split('/')[1]
    pipe = e + '_SNOWPIPE'
    landing = 'ZEBRA_DB.RAW.' + e + '_SNOWPIPE_LANDING'
    n = m['expected_records']
    if type(n) is not int or n <= 0 or m['channel'] != 'INTERNAL_REST' or m['pipe'] != 'ZEBRA_DB.RAW.' + pipe:
        raise ValueError('Invalid manifest metadata')
    if m['status'] not in ('SUBMITTED','SUBMISSION_PENDING','LOADED','PROMOTED'):
        raise ValueError('Manifest not submitted; reconcile manually')
    config = yaml.safe_load((ROOT/'config/entities.yaml').read_text(encoding='utf-8-sig'))['entities'][e]
    settings = yaml.safe_load((ROOT/'config/project_config.yaml').read_text(encoding='utf-8-sig'))
    ing = settings['ingestion']
    if config['stage_directory'] != directory or config['pipe'] != pipe or config['landing_table'] != e+'_SNOWPIPE_LANDING' or ing['stage'] != 'ZEBRA_DB.RAW.SNOWPIPE_STAGE' or ing['channel'] != 'INTERNAL_REST':
        raise ValueError('Configuration mismatch')
    load_dotenv(ROOT/'.env')
    account,user,role,key = (os.getenv(k,'').strip() for k in ('SNOWFLAKE_ACCOUNT','SNOWFLAKE_USER','SNOWFLAKE_ROLE','SNOWFLAKE_PRIVATE_KEY_FILE'))
    if not all((account,user,role,key)) or not Path(key).is_file():
        raise ValueError('Check .env and private key path')
    import snowflake.connector
    from cryptography.hazmat.primitives import serialization
    password = getpass('RSA private key passphrase: ')
    private_key = serialization.load_pem_private_key(Path(key).read_bytes(), password=password.encode() if password else None)
    del password
    der = private_key.private_bytes(serialization.Encoding.DER, serialization.PrivateFormat.PKCS8, serialization.NoEncryption())
    def save(status, **extra):
        m.update(extra, status=status, updated_at=datetime.now(timezone.utc).isoformat())
        tmp = path.with_suffix('.tmp')
        tmp.write_text(json.dumps(m,indent=2),encoding='utf-8')
        tmp.replace(path)
    with snowflake.connector.connect(account=account,user=user,role=role,private_key=der,warehouse='ZEBRA_WH',database='ZEBRA_DB',schema='RAW',autocommit=True,login_timeout=60,network_timeout=60) as conn:
        del der, private_key
        with conn.cursor() as c:
            c.execute("ALTER SESSION SET TIMEZONE='UTC'")
            c.execute(f'LIST @ZEBRA_DB.RAW.SNOWPIPE_STAGE/{directory}/')
            staged = [r for r in c.fetchall() if r[0] == 'snowpipe_stage/'+name]
            if len(staged)!=1 or not staged[0][2] or int(staged[0][1])<=0:
                raise RuntimeError('Exact stage file or checksum missing')
            size, checksum = int(staged[0][1]), staged[0][2]
            deadline = time.monotonic()+int(ing['timeout_seconds'])
            while True:
                c.execute(f"SELECT STATUS,ROW_COUNT,ROW_PARSED,FILE_SIZE,ERROR_COUNT FROM TABLE(ZEBRA_DB.INFORMATION_SCHEMA.COPY_HISTORY(TABLE_NAME=>'{landing}',START_TIME=>DATEADD(DAY,-14,CURRENT_TIMESTAMP()))) WHERE FILE_NAME=%s AND PIPE_NAME=%s AND PIPE_SCHEMA_NAME='RAW' AND PIPE_CATALOG_NAME='ZEBRA_DB'",(base,pipe))
                history = c.fetchall()
                c.execute(f'SELECT COUNT(*),COUNT(DISTINCT SOURCE_FILE_ROW_NUMBER),MIN(SOURCE_FILE_ROW_NUMBER),MAX(SOURCE_FILE_ROW_NUMBER),COUNT(DISTINCT SOURCE_FILE_CONTENT_KEY),COUNT(SOURCE_FILE_CONTENT_KEY),MIN(SOURCE_FILE_CONTENT_KEY) FROM {landing} WHERE SOURCE_FILE_NAME=%s',(name,))
                rows,unique,lo,hi,keys,nonnull,content = c.fetchone()
                if len(history)>1 or rows>n:
                    raise RuntimeError('Ambiguous load history or excess landing rows')
                if history and str(history[0][0]).upper() in ('LOAD FAILED','PARTIALLY LOADED','LOAD SKIPPED'):
                    raise RuntimeError('Snowpipe reported unsuccessful load: '+str(history[0][0]))
                if history and str(history[0][0]).upper()=='LOADED':
                    if tuple(history[0][1:]) != (n,n,size,0):
                        raise RuntimeError('COPY_HISTORY reconciliation failed')
                    if (rows,unique,lo,hi,keys,nonnull)==(n,n,1,n,1,n) and content and content.strip():
                        break
                    if rows==n:
                        raise RuntimeError('Landing metadata mismatch')
                if time.monotonic()>=deadline:
                    raise TimeoutError('Load not reconciled; do not resubmit automatically')
                time.sleep(int(ing['poll_interval_seconds']))
            metadata=dict(stage_size_bytes=size,stage_checksum=checksum,content_key=content,landed_records=rows)
            print(json.dumps(metadata,indent=2))
            def registry():
                c.execute('SELECT BATCH_ID,ROWS_LOADED FROM ZEBRA_DB.CONTROL.FILE_INGESTION_REGISTRY WHERE SOURCE_TABLE=%s AND SOURCE_FILE_NAME=%s AND SOURCE_FILE_CHECKSUM=%s AND SOURCE_FILE_CONTENT_KEY=%s AND FILE_SIZE_BYTES=%s AND INGESTION_STATUS=\'SUCCESS\'',(e,name,checksum,content,size))
                return c.fetchall()
            existing=registry()
            if not args.promote:
                print('RECONCILED; existing successful registry entries:',len(existing),'(no writes)')
                return
            if not existing:
                save('LOADED',**metadata)
                c.execute('CALL ZEBRA_DB.RAW.PROMOTE_ENTITY_SNOWPIPE_FILE(%s,%s,%s,%s,%s,%s,%s)',(e,'INTERNAL_REST',name,checksum,size,content,n))
                print('Procedure response:',c.fetchone()[0])
            existing=registry()
            if len(existing)!=1 or existing[0][1]!=n:
                raise RuntimeError('Exact successful registry entry not confirmed; inspect procedure response')
            batch=existing[0][0]
            c.execute('SELECT INGESTION_STATUS,RAW_RECORD_COUNT,PROCESSING_SOURCE_COUNT FROM ZEBRA_DB.CONTROL.BATCH_INGESTION_CONTROL WHERE BATCH_ID=%s AND SOURCE_TABLE=%s',(batch,e))
            control=c.fetchall()
            if len(control)!=1 or tuple(control[0])!=('READY',n,n):
                raise RuntimeError('Batch READY reconciliation failed')
            save('PROMOTED',batch_id=batch,**metadata)
            print('PROMOTED:',batch,'(not a processing success claim)')

if __name__=='__main__':
    main()
