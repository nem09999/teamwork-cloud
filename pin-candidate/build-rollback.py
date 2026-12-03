from pathlib import Path
base=Path(__file__).resolve().parent
parts=[]
for name in ('002-pin-gateway.sql','003-enrollment.sql'):
    s=(base/name).read_text()
    assert s.strip().endswith('commit;')
    parts.append(s.replace('begin;','',1).rsplit('commit;',1)[0])
print('begin;\n'+'\n'.join(parts)+(base/'rollback-test.sql').read_text())
