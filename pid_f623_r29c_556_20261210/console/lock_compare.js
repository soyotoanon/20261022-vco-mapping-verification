(function () {
  const panel=document.createElement('article'); panel.className='card';panel.id='lock-comparison';
  panel.innerHTML=`<div class="card-heading"><div><h2>556 nm · 功率计锁定对比</h2><p>保持当前DAC 30秒 → 开启反馈30秒 · 完成后保留曲线</p></div><button id="compare-start" class="button primary">采集30秒 + 30秒</button></div>
  <div style="padding:0 22px 20px"><p id="compare-state">等待读取设备</p><svg id="compare-chart" role="img" aria-label="未锁和已锁各30秒的实测功率" viewBox="0 0 840 270" style="width:100%;display:block"></svg>
  <div id="compare-metrics" style="display:flex;gap:32px;flex-wrap:wrap"></div><p style="font-size:12px;color:#657265;margin-top:16px">功率计实测，556 nm；RMS＝标准差÷各段均值。仅反映慢速采样，不代表宽带噪声。切换时刻按实际记录标注。</p><button id="compare-download" class="button quiet" disabled>下载本次原始记录</button></div>`;
  document.querySelector('.trend-card').before(panel);
  let latest=null,busy=false;
  const $=id=>document.getElementById(id),fmt=(v,n=4)=>Number.isFinite(v)?v.toFixed(n):'—';
  const stats=rows=>{const a=rows.map(r=>r.power_mw);if(!a.length)return null;const mean=a.reduce((s,x)=>s+x,0)/a.length,sd=Math.sqrt(a.reduce((s,x)=>s+(x-mean)**2,0)/a.length);return {count:a.length,mean_mw:mean,rms_mw:sd,rms_percent:sd/mean*100,peak_to_peak_mw:Math.max(...a)-Math.min(...a)};};
  function render(r,f){
    $('compare-start').disabled=busy||!!r?.running||!f?.connected;
    if(!r){$('compare-state').textContent=f?.connected?'已连接，可开始60秒对比':'请先连接556 nm FPGA';return;}
    latest=r;$('compare-state').textContent=`${r.phase} · ${r.source} · P=${r.kp}，I=${fmt(r.ki,6)}${r.error?' · '+r.error:''}`;
    $('compare-download').disabled=!r.rows.length;
    const v=r.rows.map(x=>x.power_mw);if(!v.length)return;
    let lo=Math.min(...v),hi=Math.max(...v),pad=Math.max((hi-lo)*.18,.002);lo-=pad;hi+=pad;
    const duration=r.duration_s||20,half=duration/2;
    const x=t=>70+t/duration*740,y=p=>220-(p-lo)/(hi-lo)*180,sw=r.switch_s??half;
    let svg=`<rect x="70" y="25" width="${x(sw)-70}" height="195" fill="#fff1df"/><rect x="${x(sw)}" y="25" width="${810-x(sw)}" height="195" fill="#eaf4ef"/><text x="245" y="18" text-anchor="middle">未锁 · 保持输出</text><text x="625" y="18" text-anchor="middle">已锁 · 反馈开启</text>`;
    for(let i=0;i<=4;i++){const val=lo+(hi-lo)*i/4;svg+=`<path d="M70 ${y(val)}H810" stroke="#dce3dc"/><text x="61" y="${y(val)+4}" text-anchor="end" font-size="12">${fmt(val,3)}</text>`;}
    for(let i=0;i<=duration;i+=duration/4)svg+=`<text x="${x(i)}" y="243" text-anchor="middle" font-size="12">${i}s</text>`;
    svg+=`<text x="8" y="18" font-size="12">mW</text><path d="M${x(sw)} 25V220" stroke="#475c51" stroke-dasharray="4 4"/>`;
    const path=r.rows.map((p,i)=>(i?'L':'M')+x(p.elapsed_s).toFixed(2)+','+y(p.power_mw).toFixed(2)).join('');
    svg+=`<path d="${path}" fill="none" stroke="#2b6d58" stroke-width="1.8"/>`;$('compare-chart').innerHTML=svg;
    $('compare-metrics').innerHTML=[['held',`未锁${half}秒`],['closed',`已锁${half}秒`]].map(([k,label])=>{
      const s=r[k]||stats(r.rows.filter(p=>p.phase===k));return `<div style="flex:1;min-width:220px"><strong>${label}</strong><div style="font-size:24px;margin:8px 0">RMS ${fmt(s?.rms_percent,3)}%</div><div>峰峰值 ${fmt(s?.peak_to_peak_mw)} mW</div><div>均值 ${fmt(s?.mean_mw)} mW · ${s?.count||0}点</div></div>`;
    }).join('');
  }
  async function refresh(){try{const q=await fetch('/api/state?channel=556',{cache:'no-store'});const d=await q.json();render(d.state.lock_comparison,d.state.fpga);}catch(e){$('compare-state').textContent=e.message;}}
  $('compare-start').onclick=async()=>{busy=true;$('compare-start').disabled=true;try{const q=await fetch('/api/lock-comparison?channel=556',{method:'POST',headers:{'Content-Type':'application/json','X-MOT-Console':'1'},body:'{}'});const d=await q.json();if(!q.ok)throw Error(d.error);render(d.state.lock_comparison,d.state.fpga);}catch(e){$('compare-state').textContent=e.message;}finally{busy=false;}};
  $('compare-download').onclick=()=>{const a=document.createElement('a'),u=URL.createObjectURL(new Blob([JSON.stringify(latest,null,2)],{type:'application/json'}));a.href=u;a.download='556nm-未锁30秒-已锁30秒.json';a.click();setTimeout(()=>URL.revokeObjectURL(u),1000);};
  refresh();setInterval(refresh,400);
})();
