import React,{useState as state,useEffect,useRef} from 'react'
import {IconDeviceLaptop,IconActivity,IconDatabase,IconCube,IconCode,IconFolder,IconStack2,IconChartBar,IconApertureFilled as Lens,IconSun,IconSearch,IconX,IconCircleFilled} from '@tabler/icons-react'
import {Icon} from '@iconify/react'
import icons from './icons.json'
import * as charts from 'echarts'
const nav='本机透视 运行状态 存储空间 软件管理 开发环境 开发项目 模型管理 AI用量'.split(' ')
nav[7]='AI 用量'
const symbols=[IconDeviceLaptop,IconActivity,IconDatabase,IconCube,IconCode,IconFolder,IconStack2,IconChartBar]
const processes=[['Xcode',62419,12.6,'4.21 GB',58],['Google Chrome',58703,4.8,'1.47 GB',47],['Python',61620,3.1,'936.4 MB',22],['Docker',59811,1.9,'2.36 GB',39],['Finder',58120,0.7,'412.8 MB',10],['AppLens',58976,0.5,'186.2 MB',11]]
const pages=[
['设备信息','芯片|M4 Pro|统一内存|32 GB|磁盘容量|1 TB|系统|macOS 15','硬件与系统|配置|详情','MacBook Pro|14 英寸|Apple Silicon;处理器|14 核|10 性能核 · 4 能效核;图形处理器|20 核|支持 Metal;神经网络引擎|16 核|Apple Neural Engine;启动磁盘|Macintosh HD|APFS'],
['实时监控','CPU|24%|GPU|13%|内存|12.4 GB|网络|6.8 MB/s','进程名称|PID|CPU|内存|线程',null],
['Macintosh HD','已使用|675 GB|可用|325 GB|开发资产|286 GB|占用率|67.5%','空间分布|占用|位置','模型文件|158 GB|~/.cache/huggingface;开发项目|86 GB|~/Developer;构建缓存|42 GB|~/Library/Developer;应用程序|94 GB|/Applications;其他文件|295 GB|/'],
['已安装','应用|5|App Store|1|官网下载|2|Homebrew|2','应用名称|大小|来源|安装路径','Xcode|12.8 GB|App Store|/Applications;Google Chrome|642 MB|官网下载|/Applications;Docker|2.36 GB|官网下载|/Applications;Visual Studio Code|510 MB|Homebrew|/Applications;Ollama|284 MB|Homebrew|/Applications'],
['工具链','运行时|3|包管理器|2|虚拟环境|6|容器|4','工具名称|版本|路径','Python|3.12.6|/opt/homebrew/bin/python3;Node.js|22.17.1|~/.nvm/versions/node;Swift|6.0|/usr/bin/swift;Homebrew|4.5.1|/opt/homebrew;uv|0.7.8|~/.local/bin/uv'],
['~/Developer','项目|5|占用|86 GB|Git 仓库|5|今日活跃|2','项目名称|大小|技术栈|最近打开','AppLens|2 GB|SwiftUI|刚刚;ml-playground|36 GB|Python · MLX|18 分钟前;agent-lab|15 GB|TypeScript|昨天;vision-kit|25 GB|PyTorch|周三;docs|8 GB|Vite|上周'],
['本地资产','模型|4|占用|158 GB|运行中|1|来源|3','模型名称|大小|来源|状态','Qwen3 8B|5 GB|Ollama|运行中;Llama 3.3 70B|42 GB|Ollama|已下载;DeepSeek R1 32B|19 GB|MLX|已下载;Qwen2.5 72B|92 GB|Hugging Face|已下载'],
['示例','总 Token|10.00M|会话|20|工具|3|模型系列|3','开发工具|Token|模型系列|占比','Codex|5.00M|GPT|50%;DeepSeek Harness|3.00M|DeepSeek|30%;Antigravity|2.00M|Gemini|20%']]
function Graph({metric,light,label}){
const ref=useRef(),[span,set]=state(60)
useEffect(()=>{
const chart=charts.init(ref.current), color=light?'#485662':'#c4c8cf',lineStyle={color:light?'#dde3ea':'#393d41'}
const values=[20,26,42,38,33,25,21,22,19,21,28,26,30,28,23,20,28,33,26,32,29,26,23,23,18,15,19,23,18,20,16,15,16,17,20,30,25,24,33,28,25,23,24,24,22,23,20,20,17,24,18,16,15,20,18,19,18,26,28,24,24]
const series=[label,'系统'].map((name,j)=>({name,type:'line',smooth:.32,showSymbol:false,lineStyle:{width:j?1.7:3},areaStyle:{color:new charts.graphic.LinearGradient(0,0,0,1,[{offset:0,color:j?'#ae9aff55':light?'#00a67d55':'#54eaba99'},{offset:1,color:'#54eaba15'}])},data:values.map((v,i)=>Math.round((j?Math.round(8+1.6*Math.sin(i*1.75)):v)*[1,.55,0.4,.28][metric]* (span===60?1:1+.3*Math.sin(i/span*60))*10)/10)}))
const unit=['%','%',' GB',' MB/s'][metric]
chart.setOption({animation:false,color:[light?'#008669':'#68f3c7',light?'#7452bc':'#aa93e6'],grid:{left:'5.7%',right:'1%',top:'7%',bottom:'14%'},tooltip:{trigger:'axis',backgroundColor:light?'#fff':'#212327',borderColor:'#7778',textStyle:{color},valueFormatter:v=>v+unit},xAxis:{type:'category',boundaryGap:false,data:values.map((_,i)=>new Date(77832000-(60-i)*span/60*1000).toISOString().slice(11,19)),axisLabel:{interval:9,fontSize:Math.max(10,ref.current.clientWidth*.014),color,alignMinLabel:'left',alignMaxLabel:'right'},axisLine:{lineStyle}},yAxis:{max:[100,100,32,20][metric],interval:[20,20,8,4][metric],axisLabel:{fontSize:Math.max(10,ref.current.clientWidth*.014),color,formatter:'{value}'+(metric<2?'%':'')},splitLine:{lineStyle}},series})
const resize=new ResizeObserver(()=>{chart.resize();chart.dispatchAction({type:'showTip',seriesIndex:0,dataIndex:42})});resize.observe(ref.current)
return ()=>{resize.disconnect();chart.dispose()}
},[metric,span,light])
return <><section><strong>{label}{metric<2?' 使用率':metric===2?' 占用':' 流量'} <small>（最近 {span===60?'60 秒':span/60+' 分钟'}）</small></strong><select value={span} onChange={e=>set(+e.target.value)}>{[60,300,900].map(x=><option key={x} value={x}>{x===60?'60 秒':x/60+' 分钟'}</option>)}</select></section><div className="graph" ref={ref}/></>}
function Logo({name,fallback:Symbol}){
const i=processes.findIndex(r=>r[0]===name)
return i<0?<Symbol/>:i===5?<Lens className="mint"/>:i===4?<img src="/finder.png"/>:<Icon icon={icons[i]}/>
}
export function App(){
const [p,page]=state(1),[light,theme]=state(()=>localStorage.getItem('applens.theme')==='day'),[metric,select]=state(0),[query,search]=state(''),[row,inspect]=state(null),[sort,order]=state([2,-1]),input=useRef()
useEffect(()=>{function key(e){if(e.key==='Escape'){inspect(null);search('')}if((e.metaKey||e.ctrlKey)&&e.key==='f'){e.preventDefault();input.current.focus()}}window.addEventListener('keydown',key);return ()=>window.removeEventListener('keydown',key)},[])
const [status,m,h,d]=pages[p],metrics=m.split('|'),heads=h.split('|'),rows=i=>i===1?processes:pages[i][3].split(';').map(r=>r.split('|'))
function go(i,r=null){page(i);inspect(r);search('');order(i===1?[2,-1]:[-1,1]);select(0)}
const [k,dir]=sort, val=x=>parseFloat(x)*(String(x).includes('GB')?1024:1)
const items=rows(p).slice().sort((a,b)=>k<0?0:dir*((val(a[k])-val(b[k]))||String(a[k]).localeCompare(String(b[k]),'zh',{numeric:true})))
const hit=s=>s.toLowerCase().includes(query.toLowerCase()),results=nav.flatMap((n,i)=>[...(hit(n)?[[i,null]]:[]),...rows(i).filter(r=>hit(r.join(' '))).map(r=>[i,r])])
return <div className={light?'shell light':'shell'}>
<aside><div className="dots">{['#ff605b','#ffbd44','#30c849'].map(color=><IconCircleFilled key={color} color={color}/>)}</div><b><Lens className="mint"/>AppLens</b>
{nav.map((n,i)=>{const S=symbols[i];return <React.Fragment key={n}>{i%4===0&&<label>{i?'开发与 AI':'我的 Mac'}</label>}<button className={p===i?'active':''} onClick={()=>go(i)}><S/>{n}</button></React.Fragment>})}
<button className="day" role="switch" aria-checked={light} onClick={()=>{
  localStorage.setItem('applens.theme',light?'night':'day')
  theme(!light)
}}><IconSun/>白天模式<span/></button>
<div className="device"><IconDeviceLaptop/><span>MacBook Pro<sub><i/>运行中 · 负载正常</sub></span></div></aside>
<main><header><div className="search"><IconSearch/><input ref={input} placeholder="搜索 App、进程、模型或功能" value={query} onChange={e=>search(e.target.value)} onKeyDown={e=>e.key==='Enter'&&results.length&&go(...results[0])}/>{query?<button onClick={()=>search('')}><IconX/></button>:'⌘F'}
{query&&<article>{results.length?results.map(([i,r])=><button key={i+(r?.[0]||'')} onClick={()=>go(i,r)}>{r?.[0]||nav[i]}<small>{r&&nav[i]}</small></button>):'未找到结果'}</article>}</div></header>
<div className="body"><h1>{nav[p]}<small><i/>{status}</small></h1>
<div className="metrics">{[0,1,2,3].map(i=><button key={i} disabled={p!==1} className={i===metric?'chosen':''} onClick={()=>select(i)}>{metrics[i*2]}<strong>{metrics[i*2+1]}</strong></button>)}</div>
{p===1&&<Graph label={metrics[metric*2]} metric={metric} light={light}/>}
<h2>{p===1?'进程':heads[0].replace('名称','')}</h2>
<div className={'table t'+p} style={{'--cols':heads.length-1}}><div>{heads.map((s,j)=><button key={s} onClick={()=>order([j,k===j?-dir:-1])}>{s}{k===j?(dir===-1?' ▾':' ▴'):''}</button>)}</div>
{items.map(r=><button key={r[0]} onClick={()=>inspect(r)}>{r.map((v,j)=><span key={j}>{!j&&<Logo name={v} fallback={symbols[p]}/>}{v}{p===1&&j===2&&<>%<em><u style={{width:v*3.15+'%'}}/></em></>}</span>)}</button>)}</div></div>
{row&&<div className="shade" onClick={()=>inspect(null)}><dialog open onClick={e=>e.stopPropagation()}><section><strong>{row[0]}</strong><button aria-label="关闭" onClick={()=>inspect(null)}><IconX/></button></section>{heads.slice(1).map((s,i)=><section key={s}>{s}<strong>{row[i+1]}{p===1&&i===1?'%':''}</strong></section>)}</dialog></div>}</main></div>}
