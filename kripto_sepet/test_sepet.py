import copy,sys,unittest,numpy as np,pandas as pd,job
from sepet_core import hedef
def tablo(n=200,m=25,seed=0):
    r=np.random.default_rng(seed);ix=pd.date_range('2026-01-01',periods=n);cs=['BTC']+[f'C{i}' for i in range(m-1)]
    c=pd.DataFrame(100*np.exp(np.cumsum(r.normal(0.001,.04,(n,m)),0)),ix,cs);return dict(c=c,q=pd.DataFrame(np.arange(m,0,-1)*1e6*np.ones((n,m)),ix,cs))
class T(unittest.TestCase):
    def test_long_kar(s):
        st=job.yeni();job.islem(st,'A',10,100,'t','x');job.islem(st,'A',0,110,'t','x')
        s.assertAlmostEqual(st['kasa'],10000+100-1-1.1);s.assertEqual(st['poz'],{})
    def test_short_kar_ve_kismi(s):
        st=job.yeni();job.islem(st,'A',-10,100,'t','x');job.islem(st,'A',-4,90,'t','x')
        s.assertAlmostEqual(st['kasa'],10000+60-1-.54);s.assertEqual(st['poz']['A']['ort'],100);s.assertAlmostEqual(job.ozsermaye(st,{'A':90}),st['kasa']+40)
    def test_yon_degisimi(s):
        st=job.yeni();job.islem(st,'A',10,100,'t','x');job.islem(st,'A',-5,90,'t','x')
        s.assertAlmostEqual(st['kasa'],10000-100-1-1.35);s.assertEqual(st['poz']['A']['ort'],90)
    def test_ekleme_ortalama(s):
        st=job.yeni();job.islem(st,'A',10,100,'t','x');job.islem(st,'A',20,110,'t','x');s.assertAlmostEqual(st['poz']['A']['ort'],105)
    def test_fonlama(s):
        st=job.yeni();st['son_fon']=1;st['poz']={'A':dict(adet=-10.,ort=100.)};g=job.get;job.get=lambda *a,**k:[dict(fundingRate='0.001',markPrice='100')]
        try: job.fonla(st,2)
        finally: job.get=g
        s.assertAlmostEqual(st['kasa'],10001)
    def test_band(s):
        st=job.yeni();job.uygula(st,{'A':.03,'B':-.2},{'A':1.,'B':1.},'t');s.assertEqual(set(st['poz']),{'B'})
        job.uygula(st,{'B':-.22},{'B':1.},'t');s.assertEqual(len(st['defter']),1);job.uygula(st,{},{'B':1.},'t');s.assertEqual(st['poz'],{})
    def test_gun_bir_kez_ve_fren(s):
        P=tablo();f=lambda cs,P:{c:float(P['c'][c].iloc[-1]) for c in cs};st=job.yeni();job.calis(st,P,'b1',f,False);s.assertTrue(st['poz'])
        k=copy.deepcopy(st);s.assertIsNone(job.calis(st,P,'b1',f,False));s.assertEqual(st,k)
        st['zirve']=1e6;job.calis(st,P,'b2',f,False);s.assertEqual(st['poz'],{});s.assertTrue(st['durdu']);job.calis(st,P,'b3',f,False);s.assertEqual(st['poz'],{})
    def test_delist(s):
        P=tablo();f=lambda cs,P:{c:float(P['c'][c].iloc[-1]) for c in cs};st=job.yeni();st['poz']={'YOK':dict(adet=5.,ort=10.)};st['son_fiyat']={'YOK':8.}
        job.calis(st,P,'b1',f,False);s.assertNotIn('YOK',st['poz'])
    def test_gelecege_bakmaz(s):
        P=tablo(260);a=hedef({k:v.iloc[:220] for k,v in P.items()})[0];Q={k:v.copy() for k,v in P.items()};Q['c'].iloc[220:]*=5;b=hedef({k:v.iloc[:220] for k,v in Q.items()})[0];s.assertEqual(a,b)
unittest.main()
