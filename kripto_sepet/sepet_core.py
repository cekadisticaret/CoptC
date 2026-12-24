import numpy as np,pandas as pd
def sinyal(P,kind='sma',ns=(20,50,100)):
    c=P['c']; o=[]
    for n in ns:
        if kind=='sma': o.append(np.sign(c-c.rolling(n).mean()))
        elif kind=='mom': o.append(np.sign(c/c.shift(n)-1))
        elif kind=='don':
            hi=c.rolling(n).max(); lo=c.rolling(n).min(); o.append(((c-lo)/(hi-lo)*2-1))
    return sum(o)/len(o)
def boyut(sig,P,univ,tv=0.25,vn=30,gross=2.0,cap=0.4,pv=True):
    """sig[-1,1] * ters oynaklik; portfoy oynakligi son 60 gunluk kovaryansla tv'ye olceklenir."""
    R=P['c'].pct_change(fill_method=None).clip(-.5,.5)
    v=(R.ewm(span=vn,min_periods=20).std()*365**.5).clip(lower=0.2)
    w=(sig.where(univ)/v).fillna(0.0)
    cols=list(w.columns[(w!=0).any()]); w=w[cols]; X=R[cols].fillna(0).values; wv=w.values; out=np.zeros_like(wv)
    lam=np.exp(-1/45); C=np.zeros((len(cols),)*2)
    for i in range(len(wv)):
        C=lam*C+(1-lam)*np.outer(X[i],X[i]); a=wv[i]
        nz=a!=0
        if i<60 or not nz.any(): continue
        z=a[nz]; s=(z@C[np.ix_(nz,nz)]@z*365)**.5
        # hedef: tum evren dolu olsaydi degil, sinyal gucune gore: guc=ort|sinyal|
        k=tv/max(s,1e-9)
        guc=np.abs(sig[cols].values[i][nz]).sum()/max(1,univ[cols].values[i].sum())
        x=z*k*(guc if pv else 1); x=np.clip(x,-cap,cap); g=np.abs(x).sum()
        if g>gross: x*=gross/g
        out[i][nz]=x
    return pd.DataFrame(out,w.index,cols)
def kirilim(P,n,m):
    """Durum makinesi: n gunluk kapanis zirvesi -> +1, n gunluk dip -> -1; m gunluk ters kanal -> 0."""
    c=P['c']; hi=c.rolling(n).max().values; lo=c.rolling(n).min().values; xh=c.rolling(m).max().values; xl=c.rolling(m).min().values; v=c.values
    p=np.zeros(v.shape[1]); O=np.zeros(v.shape)
    for i in range(len(v)):
        x=v[i]
        p=np.where((p>0)&(x<=xl[i]),0,p); p=np.where((p<0)&(x>=xh[i]),0,p)
        p=np.where(x>=hi[i],1,p); p=np.where(x<=lo[i],-1,p); p=np.where(np.isnan(x)|np.isnan(hi[i]),0,p); O[i]=p
    return pd.DataFrame(O,c.index,c.columns)
STABLE={'USDC','BUSD','TUSD','FDUSD','USDP','DAI','EUR','USTC','USDE','USD1','XUSD','RLUSD','BFUSD','GBP','AUD','PAXG','XAUT','BTCDOM','DEFI','FOOTBALL','BLUEBIRD','ALL'}
N,KANAL,TV,BAND,GROSS,TEK=20,(20,55,100),.5,.04,2.0,.4
def hedef(P):
    """P: {'c','q'} gunluk tablolar (son satir = kapanmis son gun). Doner: (son gunun hedef agirliklari, evren listesi, sinyal)."""
    mv=P['q'].rolling(60,min_periods=30).median().where(P['c'].notna()); mv=mv.where(P['c'].notna().cumsum()>=120)
    rk=mv.rank(axis=1,ascending=False); s=sinyal(P,'don',KANAL)
    W=boyut(s,P,rk<=N,tv=TV,gross=GROSS,cap=TEK); w=W.iloc[-1]; u=rk.iloc[-1]
    return w[w!=0].to_dict(),list(u[u<=N].sort_values().index),s.iloc[-1].dropna().to_dict()
