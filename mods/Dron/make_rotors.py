import numpy as np, wave
from pathlib import Path
rng=np.random.default_rng(42)
rate=24000
for name,base,seconds in [('hover',99,11),('power',143,13)]:
    t=np.arange(rate*seconds)/rate
    def noise(hz):
        pts=np.arange(0,seconds+1,1/hz)
        return np.interp(t,pts,rng.normal(size=len(pts)))
    signal=np.zeros_like(t)
    for i,offset in enumerate((-2.2,-0.5,1.3,2.4)):
        phase=2*np.pi*np.cumsum(base+offset+noise(4)*1.3+.33*noise(37))/rate+1.6*i
        blade=sum(amp*np.sin(n*phase+.3*i*n) for n,amp in [(1,.14),(2,.45),(4,.17),(6,.11),(8,.043),(10,.03),(14,.028),(16,.008)])
        signal+=blade*(.84+.055*noise(10))
    wind=noise(3200)
    wind=wind-np.convolve(wind,np.ones(67)/67,mode='same')
    signal+=.17*wind+.12*noise(550)+rng.normal(size=t.size)*.035
    signal=np.tanh(signal*.60)
    envelope=np.clip(np.minimum(t,seconds-t)/.03,0,1)
    pcm=np.rint(signal*envelope*24000).astype('<i2')
    assert 3000 < np.std(pcm) < 12000 and abs(pcm[0])<50 and abs(pcm[-1])<50
    path=Path(name+'.wav')
    with wave.open(str(path),'wb') as f:
        f.setparams((1,2,rate,0,'NONE',''))
        f.writeframes(pcm.tobytes())
    with wave.open(str(path)) as f:
        assert f.getnframes()==rate*seconds and f.getsampwidth()==2 and f.getnchannels()==1
        print(name, f.getnframes(),np.std(pcm).round(),path.stat().st_size)
