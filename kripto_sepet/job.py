"""Kripto Trend Sepeti: KAGIT portfoy. Gercek emir yok, borsa hesabina baglanmaz, yalniz acik fiyat okur, bildirim atmaz.
Kullanim: job.py daily | plan | status
Kural: 60 gunluk hacme gore en likit 20 USDT-M coin; 20/55/100 gunluk kapanis kanalindaki yere gore long/short;
oynakliga gore boyut; her gun 00:06 UTC; hedef ile mevcut fark ozsermayenin %4'unden azsa islem yok."""
import json,os,sys,time,fcntl,urllib.request,urllib.parse,datetime as dt
from concurrent.futures import ThreadPoolExecutor
import numpy as np,pandas as pd
from sepet_core import hedef,STABLE,BAND
D=os.path.dirname(os.path.abspath(__file__)); ST=os.path.join(D,'state.json'); B='https://fapi.binance.com/fapi/v1/'
KASA=10000.0; MALIYET=0.001; FREN=0.25  # zirveden %25 dususte hepsini kapat ve dur (elle incelenir)
def get(path,**q):
    for k in range(5):
        try: return json.loads(urllib.request.urlopen(B+path+'?'+urllib.parse.urlencode(q),timeout=20).read())
        except Exception as e: err=e; time.sleep(3*(k+1))
    raise RuntimeError(f'{path} {q} {err}')
def yeni(): return dict(kasa=KASA,poz={},son_bar=None,zirve=KASA,durdu=None,defter=[],egri=[],son_fon=None)
def ozsermaye(st,px): return st['kasa']+sum(p['adet']*(px[c]-p['ort']) for c,p in st['poz'].items())
def islem(st,c,yeni_adet,px,t,neden):
    """Pozisyonu yeni_adet'e getirir; kapanan kismin kari ve maliyet kasaya yazilir."""
    p=st['poz'].get(c,dict(adet=0.0,ort=0.0)); a=p['adet']; d=yeni_adet-a
    if d==0: return
    fee=abs(d)*px*MALIYET; kar=0.0
    if a!=0 and a*d<0:
        kapanan=min(abs(d),abs(a)); kar=kapanan*(px-p['ort'])*np.sign(a)
        ort=px if abs(d)>abs(a) else p['ort']
    else: ort=(p['ort']*abs(a)+px*abs(d))/(abs(a)+abs(d))
    st['kasa']+=float(kar-fee)
    if abs(yeni_adet*px)<1e-6: st['poz'].pop(c,None)
    else: st['poz'][c]=dict(adet=float(yeni_adet),ort=float(ort),acilis=p.get('acilis') if a*yeni_adet>0 else t)
    st['defter'].append(dict(t=t,coin=c,yon='AL' if d>0 else 'SAT',usdt=round(abs(d)*px,2),fiyat=px,kar=round(float(kar),2),maliyet=round(fee,2),neden=neden))
def uygula(st,w,px,t,neden='sinyal'):
    eq=ozsermaye(st,px)
    for c in sorted(set(w)|set(st['poz'])):
        cur=st['poz'].get(c,{}).get('adet',0.0)*px[c]/eq; h=w.get(c,0.0)
        if abs(h-cur)>BAND or (h==0 and cur!=0) or h*cur<0: islem(st,c,h*eq/px[c],px[c],t,neden)
def fonla(st,simdi):
    """Son calismadan beri gerceklesen fonlama odemeleri: long pozitif oranda oder, short alir."""
    if st['son_fon'] and st['poz']:
        for c,p in st['poz'].items():
            for f in get('fundingRate',symbol=c+'USDT',startTime=st['son_fon']+1,endTime=simdi,limit=1000):
                st['kasa']-=p['adet']*float(f.get('markPrice') or p['ort'])*float(f['fundingRate'])
    st['son_fon']=simdi
def veri(ek=()):
    s=get('exchangeInfo')['symbols']
    L=sorted({x['baseAsset'] for x in s if x['quoteAsset']=='USDT' and x['contractType']=='PERPETUAL' and x['status']=='TRADING' and x.get('underlyingType')=='COIN' and x['symbol']==x['baseAsset']+'USDT' and x['baseAsset'].isascii()}-STABLE)
    gun0=int(pd.Timestamp.now('UTC').normalize().timestamp()*1000)
    def one(c): return c,[r for r in get('klines',symbol=c+'USDT',interval='1d',limit=499) if r[0]<gun0 and float(r[7])>0]
    with ThreadPoolExecutor(6) as p: R=dict(p.map(one,L))
    tab=lambda j:pd.DataFrame({c:pd.Series({pd.Timestamp(r[0],unit='ms'):float(r[j]) for r in v}) for c,v in R.items() if len(v)>=30}).sort_index().asfreq('D')
    P=dict(c=tab(4),q=tab(7)); bar=pd.Timestamp(gun0,unit='ms')-pd.Timedelta('1D')
    n=int(P['c'].loc[bar].notna().sum()) if bar in P['c'].index else 0
    if n<300 or pd.isna(P['c'].loc[bar].get('BTC',np.nan)): raise RuntimeError(f'eksik veri: {bar.date()} icin yalniz {n} coin')
    P={k:v.loc[:bar] for k,v in P.items()}; return P,str(bar.date())
def fiyat(coins,P):
    t={x['symbol']:float(x['price']) for x in get('ticker/price')}
    # islemi durmus coin: son bilinen fiyat
    return {c:t.get(c+'USDT') or float(P['c'][c].dropna().iloc[-1]) for c in coins}
def yaz(st):
    tmp=ST+'.tmp'
    with open(tmp,'w') as f: json.dump(st,f,ensure_ascii=False,indent=1)
    os.replace(tmp,ST)
def calis(st,P,bar,px_fn=fiyat,fon=True):
    if st['son_bar']==bar: return None
    w,evren,sig=hedef(P); aktif=set(evren); t=dt.datetime.now(dt.UTC).isoformat(timespec='seconds')
    for c in st['poz']:
        if c not in P['c']: P['c'][c]=np.nan
    simdi=int(time.time()*1000)
    if fon: fonla(st,simdi)
    kay={c for c in st['poz'] if P['c'][c].notna().sum()==0}
    px=px_fn(sorted((set(w)|set(st['poz']))-kay),P)
    for c in kay: px[c]=st.get('son_fiyat',{}).get(c,st['poz'][c]['ort'])
    eq=ozsermaye(st,px); st['zirve']=max(st['zirve'],eq)
    if st['durdu'] or eq<st['zirve']*(1-FREN):
        st['durdu']=st['durdu'] or t; uygula(st,{},px,t,'FREN')
    else: uygula(st,w,px,t)
    st.update(son_bar=bar,son_fiyat={c:px[c] for c in st['poz']},evren=evren,hedef={c:round(v,4) for c,v in w.items()})
    st['egri'].append([bar,round(ozsermaye(st,px),2)]); return px
def ozet(st):
    px=st.get('son_fiyat',{}); eq=ozsermaye(st,px) if st['poz'] else st['kasa']
    print(st['son_bar'],f"ozsermaye {eq:.2f} zirve {st['zirve']:.2f} durdu {st['durdu']} islem {len(st['defter'])}")
    for c,p in sorted(st['poz'].items(),key=lambda x:-abs(x[1]['adet']*px[x[0]])): print(f"  {c:10s} {'LONG ' if p['adet']>0 else 'SHORT'} {abs(p['adet']*px[c]):9.2f} USDT  %{abs(p['adet']*px[c])/eq*100:.1f}  kz {p['adet']*(px[c]-p['ort']):+.2f}")
def main(k):
    with open(os.path.join(D,'state.json.lock'),'w') as l:
        fcntl.flock(l,fcntl.LOCK_EX); st=json.load(open(ST)) if os.path.exists(ST) else yeni()
        if k=='status': return ozet(st)
        bugun=str((pd.Timestamp.now('UTC').normalize()-pd.Timedelta('1D')).date())
        if k=='daily' and st['son_bar']==bugun: return print(bugun,'zaten islendi')
        P,bar=veri()
        if k=='plan': st['son_bar']=None
        calis(st,P,bar); ozet(st)
        if k=='daily': yaz(st)
def baslat(tohum):
    """Bir kez: sistemin gecmis testte su an tasidigi pozisyonlarla, bugunku fiyattan basla. tohum: {'bar','w'}"""
    if os.path.exists(ST): sys.exit('state.json zaten var')
    st=yeni(); w=tohum['w']; t=dt.datetime.now(dt.UTC).isoformat(timespec='seconds')
    fy={x['symbol']:float(x['price']) for x in get('ticker/price')}; px={c:fy[c+'USDT'] for c in w}
    for c,a in w.items(): islem(st,c,a*KASA/px[c],px[c],t,'baslangic')
    st.update(son_bar=tohum['bar'],son_fon=int(time.time()*1000),son_fiyat=px,hedef=w); st['egri'].append(['baslangic',round(ozsermaye(st,px),2)]); yaz(st); ozet(st)
if __name__=='__main__':
    k=sys.argv[1] if len(sys.argv)>1 else ''
    if k=='baslat': baslat(json.load(open(sys.argv[2])))
    elif k in('daily','plan','status'): main(k)
    else: sys.exit(__doc__)
