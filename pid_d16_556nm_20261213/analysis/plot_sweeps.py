"""Plot the eight measured sweeps and the D16 noise spectrum. Run from any directory."""
from pathlib import Path
import csv, zipfile
import numpy as np
import matplotlib as mpl
mpl.use('Agg')
from matplotlib import pyplot as plt
from matplotlib import font_manager as fm
from matplotlib.ticker import FuncFormatter, NullLocator
from scipy.signal import welch
root=Path(__file__).resolve().parents[1]
dat=root/'data'
imgs=root/'images'
imgs.mkdir(exist_ok=True)
font=next((s for s in ['Microsoft YaHei','Noto Sans CJK SC','PingFang SC','Source Han Sans SC','SimHei'] if s in {f.name for f in fm.fontManager.ttflist}), 'DejaVu Sans')
ink='#142F47'; slate='#47647A'; teal='#00786E'; lt='#DCE7EC'; orange='#C0501D'; blue='#2956A4';violet='#72418B'
mpl.rcParams.update({'font.family':font,'font.size':11.8,'axes.unicode_minus':False,'text.color':ink,
  'axes.labelcolor':slate,'axes.edgecolor':lt,'xtick.color':slate,'ytick.color':slate,'figure.facecolor':'white',
  'axes.spines.top':False,'axes.spines.right':False,'axes.spines.left':False,'axes.axisbelow':True,'axes.labelpad':7,
  'xtick.major.size':0,'ytick.major.size':0,'xtick.major.pad':7,'ytick.major.pad':7,'legend.frameon':False})
def read(name):
 with (dat/name).open(encoding='utf-8-sig')as f:return list(csv.DictReader(f))
rows=read('gain_curves.csv')
pairs=read('all_pairs.csv')
groups={r['id']:r for r in read('candidates.csv')}
def chart(title,subtitle,sz=(12.4,6.9)):
 fig=plt.figure(figsize=sz)
 fig.text(.066,.91,title,size=20,weight='bold')
 fig.text(.066,.847,subtitle,size=11.9,color=slate)
 return fig
def axes(fig,rect,xt,yt,xlim,ylim,log=False):
 ax=fig.add_axes(rect)
 if log:ax.set_xscale('log')
 ax.set_xlim(*xlim);ax.set_ylim(*ylim);ax.set_xticks(xt);ax.set_yticks(yt)
 ax.xaxis.set_major_formatter(FuncFormatter(lambda a,_:f'{a:g}'))
 ax.xaxis.set_minor_locator(NullLocator());ax.grid(axis='y',color=lt,lw=.8)
 return ax
def label(ax,x,y,msg,c,offset,ha='center'):
 ax.scatter([x],[y],s=55,color=c,edgecolor='white',linewidths=1.1,zorder=7)
 ax.annotate(msg,(x,y),xytext=offset,textcoords='offset points',ha=ha,va='center',color=c,weight='bold',fontsize=11.3,zorder=8,
  arrowprops=dict(arrowstyle='-',lw=1,color=c,shrinkA=3,shrinkB=5),bbox=dict(boxstyle='round,pad=.18',fc='white',ec='none',alpha=.94))
def save(fig,name):
 fig.savefig(imgs/name,dpi=158,metadata={'Software':'Matplotlib'});plt.close(fig)
def sweep(k):
 a=[r for r in rows if r['id']==k]
 x=np.array([float(r['kHz']) for r in a]);y=np.array([float(r['mean_dB'])for r in a])
 z=[r for r in pairs if r['id']==k and r['quality']=='ok']
 return x,y,np.array([float(r['kHz'])for r in z]),np.array([float(r['gain_dB'])for r in z])
def head(k):
 r=groups[k]
 return f"P = {float(r['kp']):g}     I = {float(r['Ki_per_sample']):.6f}     D = {float(r['D_gain']):g}     L = {r['L'] if int(r['L']) else '—'}      |      556 nm   ·   数字设定 2 mW   ·   正弦峰值 20 DAC 码"
def overview(k):
 r=groups[k];x,y,u,v=sweep(k);bw=float(r['f_3dB_kHz']);cross=float(r['f_0dB_kHz'])
 main=k=='d16'
 fig=chart(k.upper()+'   /   正弦扰动抑制频响',head(k))
 hi=max(x);lo=min(x)
 xt=[n for n in [3,4,6,10,15,20,30,50,80,120,180,265,360,490]if lo<=n<=hi]
 if lo!=4 and 4 in xt:xt.remove(4)
 floor=min(-18,int(np.floor(y.min()/3)*3))
 ax=axes(fig,[.086,.205,.87,.57],xt,list(range(floor,10,3)),(lo*.96,hi*1.06),(floor-.5,10.8),True)
 ax.axhspan(0,10.8,fc='#FFFAF4');ax.axhspan(floor-.5,0,fc='#F1F9F8')
 for ref,c in [(-3,blue),(0,slate),(6,orange)]:
  ax.axhline(ref,color=c,ls='--' if ref else '-',lw=1.1,alpha=.85)
 ax.plot(x,y,color=teal,lw=2.15,marker='o',markersize=3.9,mec='white',mew=.5,zorder=4)
 ax.scatter(u,v,s=12,color=slate,alpha=.42,zorder=3)
 ax.set_ylabel('扰动增益（dB）');ax.set_xlabel('注入频率（kHz，对数轴）')
 ax.vlines([bw,cross],floor-.5,[-3,0],colors=[blue,teal],lw=1.0,linestyles=':')
 label(ax,bw,-3,f'−3 dB   {bw:.2f} kHz',blue,(8,-56))
 label(ax,cross,0,f'0 dB   {cross:.2f} kHz',teal,(60,-25))
 pk=next(g for g in read('groups.csv') if g['编号']==k.upper())
 j=v.argmax()
 label(ax,u[j],v[j],f'{u[j]:g} kHz   +{v[j]:.2f} dB',orange,(-12,30) if u[j]/hi<.46 else (-49,30))
 if main:
  j=np.argmax(np.where((u>=220)&(u<=310),v,-np.inf))
  label(ax,u[j],v[j],f'{u[j]:g} kHz   +{v[j]:.2f} dB',orange,(-12,30))
 if pk['首个超6dB局部峰_kHz'] and pk['首个超6dB局部峰_kHz']!=f"{float(pk['对应频率_kHz']):g}":
  f=float(pk['首个超6dB局部峰_kHz']);g=float(pk['首个超6dB局部峰_dB'])
  label(ax,f,g,f'首峰  {f:g} kHz   +{g:.2f} dB',violet,(-116,30))
 ax.text(.015,.891,'+6 dB 参考线',transform=ax.transAxes,color=orange,fontsize=10.8)
 fig.text(.067,.046,f"有效频点 {len(x)} 个   ·   实线为同频点增益均值，灰点为各次测量。低于 0 dB 表示抑制，高于 0 dB 表示放大。",color=slate,fontsize=10.8)
 save(fig,k.upper()+'_sweep.png')
for k in groups:overview(k)
def zoom():
 k='d16';x,y,u,v=sweep(k);r=groups[k]
 pk=next(g for g in read('groups.csv') if g['编号']==k.upper())
 fig=chart('D16   /   带宽交点与首个超过 +6 dB 的峰',head(k),(12.4,8.65))
 ax=axes(fig,[.081,.553,.39,.213],[18,20,22,24,26,28,30],[-5,-4,-3,-2,-1,0,1,2],(18,30),(-5.3,2.2))
 for ref,c,bw,off in [(-3,blue,float(r['f_3dB_kHz']),(10,37)),(0,teal,float(r['f_0dB_kHz']),(-10,-46))]:
  ax.axhline(ref,color=c,ls='--',lw=1.1)
  ax.vlines(bw,-5.3,ref,lw=1,linestyle=':',color=c)
  label(ax,bw,ref,f'{ref} dB   {bw:.2f} kHz',c,off)
 ax.plot(x,y,'o-',lw=1.95,markersize=4.3,color=teal)
 ax.set_ylabel('平均增益（dB）');ax.set_xlabel('注入频率（kHz）')
 ax=axes(fig,[.568,.553,.39,.213],[45,50,55,60,65,70,75,80],[5.6,5.8,6,6.2,6.4],(44.8,81),(5.58,6.43))
 ax.axhline(6,color=orange,ls='--',lw=1.1)
 zz=sorted((float(i['kHz']),float(i['gain_dB'])) for i in pairs if i['trial']==pk['首峰轮次'] and i['quality']=='ok')
 ax.plot(*zip(*zz),'o-',lw=1.8,ms=4,color=teal)
 f=float(pk['首个超6dB局部峰_kHz']);g=float(pk['首个超6dB局部峰_dB'])
 label(ax,f,g,f'首峰  {f:g} kHz',violet,(3,27))
 a=float(pk['首次上穿6dB插值_kHz'])
 label(ax,a,6,f'{a:.2f} kHz  上穿',orange,(47,-36))
 j=v.argmax()
 label(ax,u[j],v[j],f'最高  {u[j]:g} kHz',orange,(9,20))
 ax.set_ylabel('复扫增益（dB）');ax.set_xlabel('注入频率（kHz）')
 for j,(a,b,ticks) in enumerate([(35,100,[40,55,70,85,100]),(235,290,[240,255,270,285]),(405,470,[410,425,440,455,470])]):
  ax=axes(fig,[.081+.305*j,.163,.265,.215],ticks,[0,2,4,6],(a,b),(-.4,8.9))
  ax.axhline(6,color=orange,ls='--',lw=1.2)
  ax.plot(x,y,'o-',color=teal,ms=3.7,lw=1.9)
  ax.scatter(u,v,color=slate,s=15,alpha=.55,zorder=4)
  i=np.argmax(np.where((u>=a)&(u<=b),v,-np.inf))
  label(ax,u[i],v[i],f'{u[i]:g} kHz   +{v[i]:.2f} dB',orange,(0,25))
  ax.set_xlabel('频率（kHz）')
  if j==0:ax.set_ylabel('增益（dB）')
 fig.text(.067,.04,'右上为单轮复扫，50 kHz 首次实测超过 +6 dB。下排实线为同频均值，灰点为实测值，标注为各频段单次最高值。',size=10.8,color=slate)
 save(fig,'D16_detail.png')
zoom()
def noise(k):
 run='n'+k[1:]
 ps=[]
 with zipfile.ZipFile(root/'raw'/(k.upper()+'.zip')) as z:
  for n in sorted(z.namelist()):
   if not (n.startswith(run) and '/noise' in n and n.endswith('.npz')):continue
   with z.open(n) as item,np.load(item) as rec:
    raw=rec['raw'];pre=rec['pre']
   y=(raw.astype(float)-pre[8]-pre[9])*pre[7]*1e3
   f,p=welch(y,fs=1/pre[4],window='hann',nperseg=len(y),noverlap=0,scaling='density')
   ps.append(p)
 m=np.mean(ps,axis=0)
 rms=np.sqrt(np.sum(m[(f>=1000)&(f<500000)])*(f[1]-f[0]))
 return f,m,rms
def spectrum():
 f,v,r=noise('d16')
 assert abs(r-float(next(z['1_500kHz_mV'] for z in read('quiet_summary.csv') if z['id']=='d16')))<.00001
 fig=chart('D16   /   关闭正弦注入后的锁定噪声','PD1 环内电压   ·   2 mW 工作点   ·   D16 取 6 段 × 12 ms   ·   采样率 10 MS/s   ·   Hann 窗')
 ax=axes(fig,[.1,.205,.856,.57],[0,50,100,150,200,250,300,350,400,450,500],[0,.5,1,1.5,2,3,4,5],(0,500),(0,5.5))
 colors=[(30,120,'#E5F5F2'),(220,310,'#FBF1E9'),(380,500,'#ECF2FA')]
 for a,b,c in colors:
  ax.axvspan(a,b,facecolor=c)
  rr=np.sqrt(np.sum(v[(f>=1000*a)&(f<1000*b)])*(f[1]-f[0]))
  ax.text((a+b)/2+(33 if a==220 else 0),4.95,f'{a}–{b} kHz',ha='center',va='center',weight='bold',fontsize=10.7)
  ax.text((a+b)/2+(33 if a==220 else 0),4.54,f'{rr:.3f} mV RMS',ha='center',va='center',color=slate,fontsize=10.5)
 for i,c in [('d16',teal),('d01',blue)]:
  fr,p,rms=noise(i) if i!='d16' else (f,v,r)
  # Aggregate 12 positive-frequency bins per 1 kHz interval.
  sm=np.sqrt(p[:6000].reshape(-1,12).mean(axis=1))*1000
  assert np.max(sm[1:])<5.5
  if i=='d16':
   j=1+np.argmax(sm[1:]);label(ax,j+.5,sm[j],f'{j}–{j+1} kHz   {sm[j]:.2f} μV/√Hz',orange,(-114,-15))
  ax.plot(np.arange(1.5,500),sm[1:],linewidth=1.35,color=c,label=f'{i.upper()}   {rms:.3f} mV RMS')
 ax.set_ylabel('电压噪声密度（μV/√Hz）');ax.set_xlabel('频率（kHz）')
 fig.text(.064,.052,'1–500 kHz 积分噪声',color=slate,size=11)
 ax.legend(loc='center left',bbox_to_anchor=(.18,-.248),ncol=2,fontsize=11)
 fig.text(.95,.052,'显示分辨率 1 kHz',color=slate,size=10.5,ha='right')
 save(fig,'D16_noise.png')
spectrum()
def table():
 fig=plt.figure(figsize=(14.8,6.45))
 fig.text(.045,.902,'556 nm   /   八组参数的扰动带宽与放大峰',fontsize=21,weight='bold')
 fig.text(.045,.831,'数字设定 2 mW   ·   正弦峰值 20 DAC 码   ·   频率单位 kHz   ·   峰值单位 dB   ·   噪声为 PD1 环内 1–500 kHz 的 mV RMS',fontsize=12.5,color=slate)
 cols=['编号','P','I / 采样','D','L','−3 dB','0 dB','首个 >6 dB 的峰','全频最高点','噪声']
 xs=[.07,.146,.235,.321,.37,.445,.517,.649,.81,.93]
 def row(y,values,fc,fg,weight):
  fig.add_artist(mpl.patches.Rectangle((.039,y-.032),.925,.067,fc=fc,ec='none',transform=fig.transFigure,zorder=-1))
  for pos,val in zip(xs,values):
   fig.text(pos,y,val,ha='center',va='center',fontsize=12.3,color=fg,weight=weight)
 row(.736,cols,ink,'white','bold')
 for j,g in enumerate(read('groups.csv')):
  def peak(f,y):
   return f'{float(f):g} / +{float(y):.2f}' if f else '—'
  selected=g['编号']=='D16'
  vals=[g['编号'],g['P'],f"{float(g['I_每采样周期']):.6f}",f"{float(g['D_滤波微分增益']):g}",g['L_滤波移位'] or '—',
        f"{float(g['负3dB带宽_kHz']):.2f}", f"{float(g['0dB带宽_kHz']):.2f}",
        peak(g['首个超6dB局部峰_kHz'],g['首个超6dB局部峰_dB']),peak(g['对应频率_kHz'],g['最高单次增益_dB']),
        f"{float(g['无正弦时PD1环内1至500kHz噪声_mV_RMS']):.3f}" if g['无正弦时PD1环内1至500kHz噪声_mV_RMS'] else '—']
  row(.666-j*.068,vals,'#D7F1E9' if selected else ('#F2F6F9' if j%2 else '#FFFFFF'),teal if selected else ink,'bold' if selected else 'normal')
 fig.text(.045,.093,'峰栏按“频率 / 增益”排列。首峰取单轮扫频中高于 +6 dB 且高于左右相邻有效点的最低频局部峰。',fontsize=11.5,color=slate)
 fig.text(.045,.038,'W04 仅覆盖 4–235 kHz，未测关正弦后的噪声。首峰栏的横线表示在已测频点中未观察到符合条件的峰。',fontsize=11.5,color=slate)
 save(fig,'first_peaks.png')
table()
