"""ZebraMart sequential single-file runner. Keep scheduled tasks suspended."""
import argparse, hashlib, json, os, subprocess, sys
from pathlib import Path
from datetime import datetime, timezone
from getpass import getpass
from dotenv import load_dotenv

ROOT = Path(__file__).resolve().parent.parent
ENTITIES = ('CUSTOMERS','RESTAURANTS','FOOD_CATEGORIES','MENU_ITEMS','MENU_ITEM_PRICES')

def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--entity', required=True, choices=ENTITIES, type=str.upper)
    p.add_argument('--file', required=True, type=Path)
    p.add_argument('--dry-run', action='store_true')
    a = p.parse_args()
    path = a.file.resolve(strict=True)
    name = a.entity.lower()+'_delta/'+path.name
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    def run(script, *args):
        subprocess.run([sys.executable, str(ROOT/'scripts'/script), *map(str,args)], cwd=ROOT, check=True)
    run('snowpipe_submit_multi.py','--entity',a.entity,'--file',path,'--dry-run')
    if a.dry_run: return
    def manifests():
        found=[]
        for f in (ROOT/'manifests').glob('*.json'):
            m=json.loads(f.read_text(encoding='utf-8-sig'))
            if m.get('entity')==a.entity and m.get('file_name')==name:
                if m.get('local_sha256')!=digest: raise RuntimeError('Filename reused with changed content')
                found.append((f,m))
        if len(found)>1: raise RuntimeError('Multiple manifests; reconcile manually')
        return found
    load_dotenv(ROOT/'.env')
    import snowflake.connector
    from cryptography.hazmat.primitives import serialization
    account,user,role,key=(os.getenv(k,'').strip() for k in ('SNOWFLAKE_ACCOUNT','SNOWFLAKE_USER','SNOWFLAKE_ROLE','SNOWFLAKE_PRIVATE_KEY_FILE'))
    if not all((account,user,role,key)): raise ValueError('Missing .env settings')
    pw=getpass('RSA passphrase for orchestration connection: ')
    pk=serialization.load_pem_private_key(Path(key).read_bytes(),password=pw.encode() if pw else None)
    del pw
    der=pk.private_bytes(serialization.Encoding.DER,serialization.PrivateFormat.PKCS8,serialization.NoEncryption())
    with snowflake.connector.connect(account=account,user=user,role=role,private_key=der,warehouse='ZEBRA_WH',database='ZEBRA_DB',schema='ORCHESTRATION',autocommit=True,login_timeout=60,network_timeout=60) as conn:
        del der,pk
        with conn.cursor() as c:
            c.execute("ALTER SESSION SET TIMEZONE='UTC'")
            def pending():
                c.execute('SELECT BATCH_ID FROM ZEBRA_DB.ORCHESTRATION.UNIFIED_PENDING_BATCHES_VW')
                return [r[0] for r in c.fetchall()]
            found=manifests()
            known=found[0][1].get('batch_id') if found else None
            if any(b!=known for b in pending()): raise RuntimeError('Unrelated or unrecognized pending batch; reconcile manually')
            if not found:
                run('snowpipe_submit_multi.py','--entity',a.entity,'--file',path)
                found=manifests()
            if len(found)!=1: raise RuntimeError('Expected one manifest')
            f,m=found[0]
            if m['status'] in ('SUBMITTED','SUBMISSION_PENDING','LOADED'):
                run('snowpipe_monitor_promote.py','--manifest',f,'--promote')
                m=json.loads(f.read_text(encoding='utf-8-sig'))
            if m['status'] not in ('PROMOTED','PROCESSED'): raise RuntimeError('Manifest requires manual recovery: '+m['status'])
            batch=m['batch_id']; n=m['expected_records']
            c.execute("SELECT COUNT(*) FROM ZEBRA_DB.CONTROL.FILE_INGESTION_REGISTRY WHERE BATCH_ID=%s AND SOURCE_TABLE=%s AND SOURCE_FILE_NAME=%s AND INGESTION_STATUS='SUCCESS' AND ROWS_LOADED=%s AND SOURCE_FILE_CHECKSUM=%s AND SOURCE_FILE_CONTENT_KEY=%s",(batch,a.entity,name,n,m['stage_checksum'],m['content_key']))
            if c.fetchone()[0]!=1: raise RuntimeError('Registry mismatch')
            def audit():
                c.execute('SELECT BATCH_STATUS,SOURCE_RECORD_COUNT,PASS_RECORD_COUNT,QUARANTINE_RECORD_COUNT,PROCESSING_REJECTION_COUNT FROM ZEBRA_DB.CONTROL.PIPELINE_BATCH_AUDIT WHERE BATCH_ID=%s',(batch,))
                return c.fetchall()
            rows=audit()
            if not rows:
                if pending()!=[batch]: raise RuntimeError('Expected only the selected pending batch')
                c.execute('SELECT BATCH_ID FROM ZEBRA_DB.ORCHESTRATION.PIPELINE_DISPATCH_QUEUE_VW')
                if c.fetchall()!=[(batch,)]: raise RuntimeError('Selected batch not uniquely eligible')
                c.execute('CALL ZEBRA_DB.ORCHESTRATION.DISPATCH_ENTITY_BATCH(%s,%s)',(a.entity,batch))
                print(c.fetchone()[0])
                rows=audit()
            if len(rows)!=1 or rows[0][0]!='SUCCESS': raise RuntimeError('Batch not confirmed SUCCESS; inspect audit')
            status,source,passed,quarantine,rejected=rows[0]
            if source!=n or passed is None or quarantine is None or passed+quarantine!=n or (rejected or 0)!=0:
                raise RuntimeError('Audit reconciliation failed; inspect batch')
            if pending(): raise RuntimeError('Pending batches remain; inspect queue')
            m.update(status='PROCESSED',batch_status=status,pass_records=passed,quarantine_records=quarantine,updated_at=datetime.now(timezone.utc).isoformat())
            tmp=f.with_suffix('.tmp'); tmp.write_text(json.dumps(m,indent=2),encoding='utf-8'); tmp.replace(f)
            print(json.dumps(dict(status='PROCESSED',batch_id=batch,source_records=source,pass_records=passed,quarantine_records=quarantine),indent=2))

if __name__=='__main__': main()
