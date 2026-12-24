"""Kripto Trend Sepeti'nin uygulama gorunumu. Salt okunur, state.json disinda bir seye dokunmaz."""
import json,os
ST=os.path.join(os.path.dirname(os.path.abspath(__file__)),'state.json')
def summary():
    st=json.load(open(ST)); fy=st.get('son_fiyat',{}); d=st['defter']
    poz=[dict(coin=c,yon='LONG' if p['adet']>0 else 'SHORT',adet=p['adet'],giris=p['ort'],son_fiyat=fy.get(c,p['ort']),tarih=p.get('acilis')) for c,p in st['poz'].items()]
    poz.sort(key=lambda p:-abs(p['adet']*p['son_fiyat'])); eq=st['kasa']+sum(p['adet']*(p['son_fiyat']-p['giris']) for p in poz)
    return dict(ok=True,algo='Kripto Trend Sepeti',baslangic=d[0]['t'] if d else None,baslangic_kasa=10000.0,kasa=st['kasa'],ozkaynak=round(eq,2),zirve=st['zirve'],durdur=bool(st['durdu']),son_bar=st['son_bar'],poz=poz,
        defter=[dict(id=i,tarih=t['t'],coin=t['coin'],yon=t['yon'],usdt=t['usdt'],fiyat=t['fiyat'],kar=t['kar']) for i,t in reversed(list(enumerate(d)))][:60],
        kurallar="En çok işlem gören 20 coin · 20/55/100 günlük kanala göre yükselende LONG, düşende SHORT · oynak coine az para · fark kasanın %4'ünü geçerse işlem · zirveden %25 düşüşte hepsini kapatıp durur · kağıt hesap")
