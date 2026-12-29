// Pure presentation for reports built by the local CLI. No filesystem, network
// calls, embedded data blobs or JavaScript in the output.
const style = `/* Offline handoff slip. System fonts only. */
:root{--ink:#142d2d;--mist:#e8eee8;--line:#d3ddd7;--green:#066b58;--rust:#993c20;--pale:#f9fbf7;--muted:#485e59;--alert:#fae7d7}
*{box-sizing:border-box}
body{margin:0;color:var(--ink);background:var(--mist);font:15px/1.58 system-ui,"Microsoft YaHei",sans-serif}
main{max-width:1016px;margin:44px auto;background:white;padding:36px 46px;border-top:7px solid var(--ink)}
header,footer,.rowline{display:flex;align-items:center;justify-content:space-between;gap:12px}
header,footer,.mark,small,th{font-weight:650;letter-spacing:.06em}
header,footer{font-size:12px;color:var(--muted)}
footer{border-top:1px solid var(--line);margin-top:30px;padding-top:14px}
.logo{display:flex;gap:9px;align-items:center;font-size:18px;font-weight:800;letter-spacing:-.04em;color:var(--ink)}
.logo:before{content:"";display:block;width:24px;height:21px;border:3px solid currentColor;background:linear-gradient(125deg,transparent 40%,#43a78c 41%,#43a78c 60%,transparent 61%)}
h1{margin:22px 0 5px;font-weight:770;letter-spacing:-.045em;font-size:clamp(29px,4vw,44px);line-height:1.25}
h2{font-size:20px;letter-spacing:-.015em;margin:32px 0 11px}
p{margin:4px 0 13px;color:var(--muted)}
.mark{display:inline-block;border-radius:4px;padding:6px 10px;background:#d7efe6;color:#005943;font-size:12px}
.warn,.danger{background:var(--alert);color:var(--rust)}
.metrics{display:grid;grid-template-columns:repeat(4,1fr);border-top:1px solid var(--line);border-bottom:1px solid var(--line);margin:23px 0;gap:1px;background:var(--line)}
.metric{background:var(--pale);padding:15px 18px}
small{display:block;color:var(--muted);font-size:12px}
strong{font-size:clamp(20px,3vw,31px);line-height:1.33;font-weight:740;letter-spacing:-.04em;overflow-wrap:anywhere}
strong.bad{color:var(--rust)}
.track{overflow:hidden;position:relative;display:grid;gap:6px;background:var(--pale);padding:16px 18px;border:1px solid var(--line)}
.axis,.lane{display:flex;gap:12px;min-height:27px;align-items:center}
.axis{color:var(--muted);font-size:12px;font-weight:600}
.axis>div,.rail{flex:1;position:relative;min-width:0}
.axis>div{display:flex;justify-content:space-between}
.axis>span,.lane>span{width:21%;overflow-wrap:anywhere}
.rail{height:20px;background:repeating-linear-gradient(to right,#e5ebe6,#e5ebe6 1px,transparent 1px,transparent 10%);border-inline:1px solid var(--line)}
.rail i{display:block;position:absolute;top:1px;bottom:1px;min-width:1px;border-radius:3px;background:#27836f}
.rail .hole{background:repeating-linear-gradient(135deg,#eca25d,#eca25d 4px,#ffdfae 4px,#ffdfae 8px)}
.rail .cross{background:#ad4727}
.key{color:var(--muted);font-size:12px;margin:9px 0}
table{width:100%;border-collapse:collapse;table-layout:fixed;font-size:14px;break-inside:auto}
thead{color:var(--muted);background:#edf3ef}
th,td{text-align:left;border-bottom:1px solid var(--line);padding:9px 12px;overflow-wrap:anywhere;vertical-align:top}
th{font-size:12px}
tr{break-inside:avoid}
td,.axis,.metric{font-variant-numeric:tabular-nums}
.cut{border-left:3px solid #d0794d;padding:9px 14px;background:#fcf3e6;margin:12px 0;color:#74381d}
.ok{color:var(--green)}
bdi{white-space:pre-wrap;overflow-wrap:anywhere}
@media(max-width:720px){body{font-size:14px}main{margin:0;padding:20px 15px}.metrics{grid-template-columns:repeat(2,1fr)}.metric{padding:11px 12px}th,td{padding:7px 5px}td{font-size:13px}.track{padding:12px 9px}.axis>span,.lane>span{width:25%}footer{align-items:flex-start;flex-direction:column}}
@media print{@page{margin:12mm;size:A4}body{background:white;font-size:11pt}main{margin:0;max-width:none;padding:0;border:0}h1{font-size:24pt}h2{break-after:avoid}thead{display:table-header-group}.track,.metrics{break-inside:avoid}*{print-color-adjust:exact}}`
const labels = ['核对通过','需要复核','无法检查']
const reasons = {
  edit_gap:'剪辑空档', edit_overlap:'剪辑重叠', edit_overrun:'镜头越界',
  duplicate_source:'编号重复', source_out_of_range:'源帧越界'
}
const scrub = s => String(s).replace(/[\u0000-\u001f\u007f\u202a-\u202e\u2066-\u2069]/g,
  c => '\\u' + c.charCodeAt(0).toString(16).padStart(4,'0'))
  .replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'})[c])
const span = x => x.first === x.last ? String(x.first) : x.first+' – '+x.last
const field = s => '<bdi>'+scrub(s)+'</bdi>'
const metric = (k,n,bad=false) => '<div class="metric"><small>'+scrub(k)+'</small><strong'+
  (bad?' class="bad"':'')+'>'+scrub(n)+'</strong></div>'
const limit = 120
function table(title, headers, total, entries) {
  if (!total) return ''
  const rows = []
  for (const item of entries) {
    rows.push('<tr>'+item.map(v=>'<td>'+field(v)+'</td>').join('')+'</tr>')
    if (rows.length >= limit) break
  }
  return '<h2>'+scrub(title)+' · '+total+'</h2><table><thead><tr>'+
    headers.map(b=>'<th>'+scrub(b)+'</th>').join('')+
    '</tr></thead><tbody>'+rows.join('')+'</tbody></table>'+
    (total>rows.length ? '<p class="cut">仅展示前 '+rows.length+' 条。其余 '+(total-rows.length)+
     ' 条请查看 JSON 完整报告。</p>' : '')
}
function* rows(data, pick) {
  for (const item of data) yield pick(item)
}
function figure(t) {
  const spans = t.shots.map(s=>s.edit).concat(t.gaps)
  if (!spans.length) return ''
  const first = Math.min(...spans.map(x=>x.first)), last = Math.max(...spans.map(x=>x.last))
  const n = last-first+1
  const max = 18
  let clipped = false
  const bar = (x,c='') => {
    const left = (x.first-first)*100/n, width=(x.last-x.first+1)*100/n
    return '<i class="'+c+'" title="'+scrub(span(x))+'" style="left:'+left+'%;width:'+width+'%"></i>'
  }
  function lane(id,spans,c) {
    if (spans.length>limit) clipped=true
    return '<div class="lane"><span>'+field(id)+'</span><div class="rail">'+
      spans.slice(0,limit).map(v=>bar(v,c)).join('')+'</div></div>'
  }
  const lanes = t.shots.slice(0,max).map(a=>lane(a.id,[a.edit],''))
  if(t.gaps.length) lanes.push(lane('空档',t.gaps,'hole'))
  if(t.overlaps.length) lanes.push(lane('重叠',t.overlaps.slice(0,limit+1).map(v=>v.edit),'cross'))
  return '<h2>镜头排布</h2><div class="track"><div class="axis"><span>全片帧号</span><div><b>'+
    first+'</b><b>'+last+'</b></div></div>'+lanes.join('')+'</div>'+
    '<p class="key">横条表示镜头在剪辑中的位置。两端都计入。橙色斜线标出空档，砖红色标出重叠。短区间至少绘制一个像素。</p>'+
    (clipped||t.shots.length>max?'<p class="cut">图中最多显示前 18 个镜头，每行最多 120 段。请以明细和 JSON 为准。</p>':'')
}
function* defects(list) {
  for (const shot of list) {
    const c = shot.coverage
    for (const x of c.missing) yield [shot.id,'缺帧',span(x)]
    for (const x of c.repeated) yield [shot.id,'重复',x.frame+' × '+x.count]
    for (const n of c.outside) yield [shot.id,'越界',n]
  }
}
function* images(groups) {
  for (const g of groups) for (const f of g.failures)
    yield [g.id,f.file,f.frame??'—',f.error ?? f.different.join(', ')]
}
function body(r) {
  if (r.status===2) return '<h1>未能生成交接清单</h1><p class="cut">'+
    field(r.error)+(r.id?' · '+field(r.id):'')+'</p><p>请核对输入和运行环境，修正后重新检查。</p>'
  const t=r.timeline, jobs=r.worklist
  const list=t?.shots ?? [{id:'本镜头',coverage:r.coverage}]
  const groups=r.folders ?? (r.failures ? [{id:'本镜头',failures:r.failures}] : [])
  const count = fn => list.reduce((n,v)=>n+fn(v.coverage),0)
  const sum = k => count(c=>Number(c[k]))
  const missing=sum('expected')-sum('present')
  const imageErrors=groups.reduce((n,f)=>n+f.failures.length,0)
  const issues=count(c=>c.missing.length+c.repeated.length+c.outside.length)
  const title = t ? '分镜交接单' : '序列交接单'
  const scope = r.expected ? '核对文件名、编号和 PNG 帧头。未解码像素，也未验证完整文件。' :
    '仅核对清单中的帧号与剪辑位置。未检查图片。'
  let s='<h1>'+title+'</h1><p>'+scope+'</p><div class="metrics">'+
    metric('镜头数',list.length)+metric('应有帧数',sum('expected'))+metric('不同的范围内帧号',sum('present'))+
    metric('缺帧数',missing,missing>0)+'</div>'
  if (r.expected) {
    if (r.prefix) s+='<p>帧名前缀必须完全匹配 '+field(r.prefix)+'，其他 PNG 也会列入问题表。</p>'
    const e=r.expected
    s+='<p>'+e.width+' × '+e.height+' · '+e.depth+' 位 · 颜色类型 '+e.color+
      (e.interlaced?' · Adam7':' · 非隔行')+' · '+r.inspected+' / '+r.png_entries+' 个文件已读取</p>'
  }
  if (t) {
    s+=figure(t)+table('剪辑空档',['未分配的全片帧号'],t.gaps.length,rows(t.gaps,x=>[span(x)]))+
       table('镜头重叠',['镜头 A','镜头 B','冲突区间'],t.overlaps.length,rows(t.overlaps,x=>[x.a,x.b,span(x.edit)]))+
       table('超出全片范围',['镜头','区间'],t.overruns.length,rows(t.overruns,x=>[x.id,span(x.edit)]))
  }
  s+=table('源帧问题',['镜头','问题','源帧及份数'],issues,defects(list))
  s+=table('文件异常',['镜头','文件名','编号','原因或差异项'],imageErrors,images(groups))
  if(jobs?.holds.length){
    s+='<h2>暂缓补渲</h2><p class="cut">先解决'+jobs.holds.map(k=>scrub(reasons[k]??k)).join('、')+
       '。当前没有可派发批次。</p>'
  } else if(jobs?.jobs.length) {
    s+='<p>计划补渲 '+scrub(jobs.frames)+' 帧。仅供核对，未执行渲染。</p>'
    s+=table('补渲批次',['镜头','源帧','全片位置'],jobs.jobs.length,
          rows(jobs.jobs,j=>[j.id,span(j.source),span(j.edit)]))
  } else if(t && !jobs) {
    s+=table('缺帧映射',['镜头','源帧','全片位置'],t.repairs.length,
          rows(t.repairs,x=>[x.id,span(x.source),span(x.edit)]))
  }
  s+=table('镜头汇总',['镜头','全片位置','已收编号','应有帧数'], list.length,
      rows(list,x=>[x.id,x.edit?span(x.edit):'—',x.coverage.present,x.coverage.expected]))
  return s
}
export function html(report){
  const status=report.status
  const label=labels[status]
  return '<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">'+
    '<meta http-equiv="Content-Security-Policy" content="default-src \'none\'; style-src \'unsafe-inline\'; base-uri \'none\'; form-action \'none\'">'+
    '<meta name="viewport" content="width=device-width,initial-scale=1">'+
    '<title>ReelCheck · '+label+'</title><style>'+style+'</style></head><body><main>'+
    '<header><div class="logo">ReelCheck</div><span class="mark'+(status?' warn':'')+'">'+label+'</span></header>'+
    body(report)+'<footer><span>REELCHECK &nbsp; / &nbsp; 离线报告</span><span>退出码 '+status+
    ' &nbsp; · &nbsp; 镜头或文件名可能包含敏感信息，请核对后再转发。</span></footer></main></body></html>'
}
