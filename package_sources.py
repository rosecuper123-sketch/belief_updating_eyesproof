"""Copy project-owned source snapshots; no participant data or installed libraries."""
from pathlib import Path
import csv, hashlib, shutil

SOURCE = Path(r'D:\科研项目\dynamic lr in belief updating')
DEST = Path(__file__).resolve().parent
roots = [SOURCE/'眼动demo'/'眼动实验程序', SOURCE/'眼动demo'/'眼动实验程序_mouse_tracking_v1_20260726', SOURCE/'眼动script']
roots += [SOURCE/'眼动demo'/'analysis'/x for x in ('alignment','model_fitting','eyelink_integrated_pipeline','pupil_trial_trajectory','blink_trial_analysis','mouse_tracking_analysis_v1_20260726')]
skip = {'@edf2mat','rlib','edfmex','edf2mat','data','data_eye','data_behav','data_valid','behavdata','eyedata','behave data','output','outputs','fits','derived','derivatives','aligned','analysis_data','__pycache__','.git','.claude','第一印象程序'}
rows=[]
for root in roots:
    for file in sorted(root.rglob('*')):
        if not file.is_file(): continue
        rel=file.relative_to(root)
        if any(x.lower() in skip or x.lower().startswith(('backup','code_backup','.')) for x in rel.parts[:-1]): continue
        if file.suffix.lower() not in {'.m','.r','.py','.stan'} and file.name.lower() not in {'requirements.txt','readme.md','changelog.md','config.yaml','config.yml','pyproject.toml'}: continue
        if any(x in file.stem.lower() for x in ('_before_','_backup','_bak')): continue
        target=DEST/'code'/file.relative_to(SOURCE)
        target.parent.mkdir(parents=True,exist_ok=True)
        shutil.copyfile(file,target)
        digest=hashlib.sha256(file.read_bytes()).hexdigest()
        assert hashlib.sha256(target.read_bytes()).hexdigest()==digest
        rows.append({'source_relative':file.relative_to(SOURCE).as_posix(),'repository_path':target.relative_to(DEST).as_posix(),'bytes':file.stat().st_size,'sha256':digest})
with (DEST/'SOURCE_MANIFEST.csv').open('w',encoding='utf-8-sig',newline='') as f:
    w=csv.DictWriter(f,fieldnames=rows[0]);w.writeheader();w.writerows(rows)
print('Copied',len(rows),'files;',sum(x['bytes'] for x in rows),'bytes')
