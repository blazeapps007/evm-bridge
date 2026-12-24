// One line for each Slither result, in the order of slither.json. node slither-list.js <slither.json>
const d=JSON.parse(require('fs').readFileSync(process.argv[2],'utf8')).results.detectors;
d.forEach((r,i)=>{const e=r.elements.filter(x=>x.type==='function'||x.type==='node'||x.type==='variable'||x.type==='contract');
 const f=r.elements.find(x=>x.type==='function')||e[0]; const c=(f.type_specific_fields&&f.type_specific_fields.parent&&f.type_specific_fields.parent.name)||'';
 const nodes=r.elements.filter(x=>x.type==='node').map(x=>x.source_mapping.lines[0]+':'+x.name.replace(/\s+/g,' ').slice(0,70)).slice(0,3).join(' ; ');
 const l=f.source_mapping.lines; console.log([i,r.check,r.impact,f.source_mapping.filename_relative.replace('src/','')+':'+l[0]+'-'+l[l.length-1],(c&&f.type!=='contract'?c+'.':'')+f.name,nodes].join('|'))});
