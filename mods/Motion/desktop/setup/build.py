"""Create only the self-contained Windows installer. Never package the development tree."""
import argparse
import hashlib
import tempfile
import zipfile
import os
import subprocess
import re
from pathlib import Path

def manifest(root):
    for name in (
        'Studio/Kamovice.exe','Studio/Kamovice.ico','Studio/motion_atlas.dll',
        'Studio/Engine/motionreader.exe','Studio/Engine/motionparts.exe',
        'Studio/Blender/Sequence.py','Studio/Blender/ViseLive.py',
        'Studio/VISE/scripts/KamoviceLive.luau','Studio/VISE/scripts/MotionStudioPair.luau',
        'Studio/VISE/scripts/MotionStudioPose.luau','Licenses/GPL-3.txt','Licenses/VISE.txt',
        'Licenses/OpenRAGE/LICENSE','Licenses/OpenRAGE/NOTICE.md',
        'Licenses/OpenRAGE/third_party_licenses.json','Licenses/OpenRAGE/THIRD_PARTY_LICENSES.md',
        'Studio/Engine/OpenRage/LICENSE','Studio/Engine/OpenRage/LICENSE-third-party.md',
        'Studio/Engine/OpenRage/gta6_names/vocabulary.txt',
    ):
        yield name
    for name in ('cast.tsv','cliplist.tsv','hc_motion85.zcd','Interiors.tsv','Leonida.jpg','Materials.tsv',
                 'models.tsv','Opal.jpg','outfits.tsv','scenarios.tsv','WardItems.jsonl','wardrobe.tsv'):
        yield 'Studio/Library/'+name
    for name in ('handlers.tsv','names-fields.tsv','names-methods.tsv','names-native-hash-slots.tsv',
                 'names-programs.tsv','names-text.tsv','names-text64.tsv','names-types.tsv',
                 'natives-gta6-labels.tsv','natives-gta6-merged.json'):
        yield 'Studio/Engine/OpenRage/gta6_script_names/'+name
    for folder,pattern,min_count in (
        ('Studio/Library/LooksHD',r'[A-Za-z0-9_-]+\.json',2634),
        ('Studio/Local/Atlas/Leonida',r'[0-5]-[0-9]+-[0-9]+\.jpg',993),
    ):
        files=sorted(p.name for p in (root/folder).iterdir() if re.fullmatch(pattern,p.name))
        if len(files)<min_count:
            raise ValueError(f'Incomplete {folder} ({len(files)})')
        for filename in files:
            yield folder+'/'+filename

def prepare(root,source,output,extract):
    paths=list(manifest(root))+["Navod.txt"]
    sha={}
    staged=set(['Studio/Kamovice.exe','Studio/Engine/motionparts.exe','Studio/Engine/motionreader.exe','Studio/motion_atlas.dll'])
    output.parent.mkdir(exist_ok=True,parents=True)
    if output.exists():
        raise FileExistsError(output)
    with tempfile.TemporaryDirectory(dir=output.parent) as temp:
        payload=Path(temp)/'payload.bin'
        with zipfile.ZipFile(payload,'w',zipfile.ZIP_DEFLATED,compresslevel=6) as z:
            for name in paths:
                base=source if name in staged else root
                file=Path(__file__).with_name('README.txt') if name=='Navod.txt' else base/name
                if file.resolve()!=file or file.is_symlink() or not file.is_file():
                    raise ValueError(file)
                data=file.read_bytes()
                if not data:
                    raise ValueError('Empty file '+name)
                for marker in ('github_pat_', 'ghp_', str(Path.home()), str(root), str(source)):
                    for spelling in {marker, marker.replace(chr(92), '/')}:
                        if spelling.encode() in data or spelling.encode('utf-16-le') in data:
                            raise ValueError('Local paths or secrets in '+name)
                sha[name]=hashlib.sha256(data).digest()
                z.writestr(name,data,compress_type=zipfile.ZIP_STORED if name.endswith('.jpg') else zipfile.ZIP_DEFLATED)
        compiler=Path(os.environ['WINDIR'])/'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
        binary=Path(temp)/output.name
        subprocess.run([compiler,'/nologo','/target:winexe','/platform:x64','/optimize+','/codepage:65001',
            '/r:System.Windows.Forms.dll','/r:System.IO.Compression.dll','/win32icon:'+str(root/'Studio/Kamovice.ico'),
            '/resource:'+str(payload)+',Payload','/out:'+str(binary),str(Path(__file__).with_name('Setup.cs'))],check=True)
        subprocess.run([binary,'--extract',extract],check=True,timeout=240)
        dest=extract/'Kamovice'
        unpacked={p.relative_to(dest).as_posix():p for p in dest.rglob('*') if p.is_file()}
        if set(unpacked)!=set(sha):
            raise ValueError('Installed paths mismatch')
        for name,f in unpacked.items():
            if hashlib.sha256(f.read_bytes()).digest()!=sha[name]:
                raise ValueError('Checksum mismatch '+name)
        binary.rename(output)
        print('Verified',len(sha),'files. Installer',output.stat().st_size,'installed',sum(f.stat().st_size for f in unpacked.values()))

if __name__=='__main__':
    args=argparse.ArgumentParser()
    args.add_argument('output',type=Path)
    args.add_argument('extract',type=Path)
    args.add_argument('--root',type=Path,required=True,help="Complete runtime tree containing Studio and Licenses")
    args.add_argument('--stage',type=Path)
    a=args.parse_args()
    repo=Path(__file__).resolve().parents[3]
    if any(p.resolve().is_relative_to(repo) for p in (a.output,a.extract)):
        args.error("Keep build outputs outside the checkout")
    prepare(a.root.resolve(),(a.stage or a.root).resolve(),a.output.resolve(),a.extract.resolve())
