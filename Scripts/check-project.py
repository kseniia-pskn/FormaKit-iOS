import json, re, plistlib, xml.etree.ElementTree as E
from pathlib import Path
d=plistlib.loads(Path('Forma.xcodeproj/project.pbxproj').read_bytes())
obj=d['objects']
root=obj[d['rootObject']]
assert len(root['targets'])==2
def configurations(item):
 return {obj[key]['name']:obj[key]['buildSettings']
         for key in obj[item['buildConfigurationList']]['buildConfigurations']}
# A concrete Debug simulator must use the same architecture as local Swift packages.
project=configurations(root)
assert project['Debug']['ONLY_ACTIVE_ARCH']=='YES'
for item in [root,*(obj[t] for t in root['targets'])]:
 configs=configurations(item)
 assert configs['Debug'].get('ONLY_ACTIVE_ARCH','YES')=='YES'
 assert configs['Release'].get('ONLY_ACTIVE_ARCH','NO')=='NO'
 for settings in configs.values():
  assert not any(k.split('[')[0] in ('ARCHS','EXCLUDED_ARCHS') for k in settings)
for ref in re.findall(r'<string>(A[A-F0-9]{23})</string>',Path('Forma.xcodeproj/project.pbxproj').read_text()):
 assert ref in obj
for ref in E.parse('Forma.xcodeproj/xcshareddata/xcschemes/Forma.xcscheme').iter('BuildableReference'):
 t=ref.attrib['BlueprintIdentifier']
 assert t in root['targets'] and obj[obj[t]['productReference']]['path']==ref.attrib['BuildableName']
for folder,target in zip(['App','UITests'],root['targets']):
 src,fr,res=map(obj.get,obj[target]['buildPhases'])
 paths=lambda phase:{Path(obj[obj[f]['fileRef']]['path']) for f in phase['files']}
 assert paths(src)==set(Path(folder).glob('*.swift'))
 assert all(p.exists() for p in paths(res))
 if folder=='App':
  assert paths(res)=={Path('App/Media.xcassets'),Path('App/Localizable.xcstrings'),Path('App/Services.json'),Path('App/PrivacyInfo.xcprivacy')}
  assert plistlib.loads(Path('App/PrivacyInfo.xcprivacy').read_bytes())['NSPrivacyAccessedAPITypes'][0]['NSPrivacyAccessedAPITypeReasons']==['CA92.1']
  assert {obj[obj[f]['productRef']]['productName'] for f in fr['files']}=={'FormaDesign','ShopCore','StoreModel'}
for f in Path('App/Media.xcassets').glob('**/Contents.json'):
 for item in json.loads(f.read_text()).get('images',[]):
  if 'filename' in item: assert (f.parent/item['filename']).exists()
strings=json.loads(Path('App/Localizable.xcstrings').read_text())['strings']
keys=Path('App/Language.swift').read_text().split('case ',1)[1].split('}',1)[0]
assert {k.strip() for k in keys.split(',')}==set(strings)
for k,v in strings.items():
 for lang in ['en','uk','ru']:assert v['localizations'][lang]['stringUnit']['value'].strip()
print('Verified project, scheme, assets and',len(strings),'keys in 3 languages')
