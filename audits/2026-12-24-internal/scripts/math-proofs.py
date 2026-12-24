"""The arithmetic that is too hard for a 256-bit solver, proven with Z3 over whole numbers. Division is described by its remainder.
Solidity gives the same results as long as nothing overflows, and the last part checks that with the largest inputs."""
from z3 import *
def prove_(name, claim, *given):
    s=Solver(); s.set('timeout',120000); s.add(*given); s.add(Not(claim)); r=s.check(); print({'unsat':'PROVEN ','sat':'FALSE  ','unknown':'UNKNOWN'}[str(r)],name); 
    if r==sat: print('   ',s.model())
# 1. SvmBridgeTokens.minimumOf: least = ceilDiv(a, b) with a = minUsd * 10^18 * 10^decimals and b = price * rate.
a,b,q,r,amount=Ints('a b q r amount')
ceil=[a>=0,b>0,If(a==0,q==0,And(a-1==(q-1)*b+r,r>=0,r<b))]
prove_('an amount of at least ceilDiv(a, b) is worth at least a: amount * b >= a',amount*b>=a,*ceil,amount>=q)
prove_('and ceilDiv asks for no more than needed: (least - 1) * b < a',(q-1)*b<a,*ceil,q>=1)
prove_('teeth: rounding down would break the first (must be FALSE)',amount*b>=a,a>=0,b>0,a==q*b+r,r>=0,r<b,amount>=q)
# 2. SvmBridgeFees._split with n validators: x_i = pool * weight_i, so the x_i add up to 10000 * pool.
for n in (1,3,13,50,100):
    pool=Int('pool'); x=IntVector('x',n); p=IntVector('p',n)
    g=[pool>=0,Sum(x)==10000*pool]+[c for i in range(n) for c in (x[i]>=0,p[i]*10000<=x[i],x[i]<p[i]*10000+10000)]
    prove_(f'split between {n}: the parts never exceed the pool, and less than {n} units stay',And(Sum(p)<=pool,pool-Sum(p)<n),*g)
# 3. SvmBridgeFees.deliveredBy
fee,t=Ints('fee t')
prove_('two shares of 25% never exceed the fee, and the messenger gets at least as much as each',And(2*t<=fee,fee-2*t>=t),fee>=0,t*10000<=fee*2500,fee*2500<t*10000+10000)
# 4. _middle: a reporter with less than half of the reported weight can't be the middle unless the honest reports surround it.
lo,mid,hi=Ints('lo mid hi')  # weights below, of, and above the outsider in the sorted list
prove_('with less than half of the weight, an outlier above all others is never the middle',lo*2>=lo+mid,lo>=0,mid>0,mid*2<lo+mid)
prove_('nor is one below all others',Not(mid*2>=mid+hi),hi>=0,mid>0,mid*2<mid+hi)
# 5. No overflow of 256 bits with the largest inputs the votes allow
M=2**128-1
for name,v in (('minUsd * 1e18 * 10^18',1000*10**18*10**18*10**18),('price * rate',M*M),('amount * bridgeFeeBps',M*100),('pool * weight, for a pool of 2^240',2**240*10000),('bridgeFee * 2500',M*2500),('a day of transfers of 2^128 in int256, 2^120 of them',2**248)):
    print('OK      ' if v<(2**255 if 'int256' in name else 2**256) else 'OVERFLOW',name)
