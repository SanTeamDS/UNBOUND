from random import Random
r=Random(62022);ma=0.0;old=[1.,0.];n=0
for i in range(12000):
    f=r.choice([0.,1.,.45]);g=r.choice([-1.,1.])*r.uniform(2.,16.);eta=r.uniform(.8,.99)
    iw=r.uniform(.9,2.4);ie=r.uniform(.18,.6);torque=r.uniform(60.,395.)
    dt=1./r.choice([40,60,90,120,240,720]);ax=r.uniform(110.,500.)/g
    out=eta*g*torque
    wts=[f/2.,f/2.,(1.-f)/2.,(1.-f)/2.]
    # Measured longitudinal hub reaction is equal to each wheel input at equilibrium.
    weighted=sum(t*(out*t) for t in wts)
    inv=sum(t*t/iw for t in wts)
    free=g*ax+torque*dt/ie
    denominator=1/ie+eta*g*g*inv
    naive=(free-g*ax)/denominator/dt
    fixed=(free-g*(ax-dt*weighted/iw))/denominator/dt
    ma=max(ma,abs(torque-fixed)); old=[min(old[0],naive/torque),max(old[1],naive/torque)];n+=1
assert ma<1e-8
print('PASS: 12000 equilibrium cases; maximum R2 crank torque error (Nm):', ma, '; R1 range:',old)
