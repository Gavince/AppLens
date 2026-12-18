const projects = [
  {name:'Atlas', tokens:82, price:41.82, coverage:85, disk:2.8},
  {name:'Orbit', tokens:58.2, price:46.56, coverage:100, disk:1.6}
]
function compare(index){
 const p=projects[index]
 document.querySelectorAll('[data-project]').forEach((button,i)=>{
   button.classList.toggle('active',i===index)
   button.setAttribute('aria-pressed',i===index)
   button.onclick=()=>compare(i)
 })
 $('quote').innerHTML=`<div class="money">$${p.price.toFixed(2)}</div>
 <div class="row item">项目用量<b>${p.tokens}M Token</b></div>
 <div class="row">计价覆盖率<b>${p.coverage}%</b></div>
 <div class="row">未计价用量<b>${p.coverage===100?'0': '12.30M'}</b></div>
 <small>模拟价格 · 仅含已计价部分，与实际账单可能不同</small>`
}
compare(0)
function updateSpace(){
 const size=Array.from(document.querySelectorAll('.item input:checked')).reduce((a,b)=>a+Number(b.value),0)
 $('space').textContent=size.toFixed(1)+' GB'
}
document.querySelectorAll('.item input').forEach(input=>input.onchange=updateSpace)
updateSpace()
document.querySelectorAll('[data-jump]').forEach(a=>a.onclick=()=>render(Number(a.dataset.jump)))
function draw(data,v,t,label,unit,index,max){
 function select(i){
   Array.from($('bars').children).forEach((bar,j)=>bar.setAttribute('aria-pressed',i===j))
   const n=data[i]
   const weights=v===1?[44,33,23]:i%2?[65,25,10]:[25,55,20]
   const names=v===1?['开发工具','浏览器','其他']:['Codex','Antigravity','Claude Code']
   const values=weights.map(w=>n*w/100)
   const time=label(i)+(data.length===24?':00 – '+String(i+1).padStart(2,'0')+':00':'')
   $('focus').innerHTML='<header><strong>'+time+' · '+n+unit+'</strong><p>'+(v===1?'资源占用构成':'工具用量分布')+'</p></header>'+
   (n===0?'该时段暂无记录':names.map((name,j)=>`<div><div class="row">${name}<b>${values[j].toFixed(v===1?1:2)}${unit}</b></div><div class="track"><i style="width:${weights[j]}%;--color:${['#396cf6','#8059ea','#0bb7b2'][j]}"></i></div></div>`).join(''))
 }
 $('bars').replaceChildren(...data.map((n,i)=>{
   const button=document.createElement('button')
   button.title=label(i)+' · '+n+unit
   button.setAttribute('aria-label',button.title)
   button.innerHTML=`<i style="height:${n/max*94}%"></i><span>${data.length>10&&i%3?'':label(i)}</span>`
   button.onclick=()=>select(i)
   return button
 }))
 select(index)
}
