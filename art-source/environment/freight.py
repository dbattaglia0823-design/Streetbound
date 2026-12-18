"""ISO box and refrigerated semitrailer. Drawbar end is at negative X."""
from math import pi


def doors(yard,x,w,z,h,paint):
    b=yard.box
    for s in (-1,1):
        b("Rear leaf",(x,s*w*.226,z+h/2),(.08,w*.44,h-.22),paint)
        for t in (.14,.34):
            y=s*t*w
            b("Lock rod",(x+.062,y,z+h/2),(.045,.045,h-.14),"Zinc",form="round")
            for f in (.16,.42,.84):
                b("Guide",(x+.075,y,z+f*h),(.065,.098,.088),"Chrome",.012)
            b("Handle",(x+.086,y-s*.12,z+h*.32),(.068,.29,.053),"Slate")
        for f in (.2,.5,.8):
            b("Hinge",(x+.048,s*w*.429,z+h*f),(.066,.22,.12),"Zinc",.012)


def container(yard,w,d):
    b=yard.box
    b("Corrugation bed",(-.058,0,1.29),(w-.32,d-.165,2.41),"Cobalt")
    for i in range(21):
        x=(i-10)*.267-.04
        b("Pressed rib",(x,0,2.514),(.151,d-.48,.065),"Cobalt",.029)
        for s in (-1,1):
            b("Side rib",(x,s*(d*.5-.083),1.298),(.151,.084,2.24),"Cobalt")
    for s in (-1,1):
        for z in (.076,2.51):
            b("Channel",(0,s*(d/2-.086),z),(w-.035,.151,.15),"Automotive",.018)
            b("Cross member",(s*(w/2-.16),0,z),(.148,d-.08,.15),"Cobalt",.019)
            for end in (-1,1):
                x=end*(w/2-.127)
                y=s*(d/2-.11)
                b("Corner casting",(x,y,z),(.248,.219,.152),"Zinc",.019)
                b("Twistlock slot",(x,y,z+.077),(.128,.078,.016),"Tar",.007)
                if z<1:
                    b("Corner post",(x,y,1.29),(.149,.149,2.36),"Automotive")
    doors(yard,w/2-.142,d,.073,2.46,"Cobalt")


def reefer(yard,w,d):
    b=yard.box
    for s in (-1,1):
        b("Chassis",(.09,s*.52,.996),(w-.81,.15,.34),"Slate")
        b("Parking leg",(-3.8,s*.9,.62),(.16,.17,1.24),"Zinc")
        b("Foot",(-3.8,s*.9,.05),(.37,.33,.1),"Slate")
        for x in (4.19,5.49,6.79):
            for mat,r,offset,depth in [("Rubber",1.02,.93,.52),("Zinc",.66,1.193,.063),("Tar",.46,1.22,.04),("Chrome",.231,1.244,.038)]:
                b("Tandem wheel",(x,s*offset,.512),(r,r,depth),mat,.023,(pi/2,0,0),"round")
    b("Insulated body",(.236,0,2.607),(w-.812,d-.143,2.87),"Ivory")
    doors(yard,w/2-.15,d,1.19,2.87,"Ivory")
    for s in (-1,1):
        for z in (1.24,4.02):
            b("Rub rail",(.2,s*(d/2-.06),z),(w-.78,.11,.136),"Zinc",.014)
        for i in range(16):
            b("Conspicuity tape",(-6.95+i*.956,s*(d/2-.02),1.253),(.469,.04,.098),"Enamel" if i%2 else "Ivory",.006)
        for x in (-7.14,-3.8,1.31,5.12,7.55):
            b("Clearance lamp",(x,s*1.211,4.104),(.128,.07,.051),"Amber")
        b("Tail lamp",(w/2-.06,s*1.024,1.136),(.111,.41,.15),"Enamel")
    for i in range(16):
        b("Bonded seam",(-6.94+i*.95,0,4.046),(.027,d-.195,.017),"Stone",.004)
    b("Cooler case",(-w/2+.292,0,2.97),(.57,2.09,2.02),"Slate",.12)
    for y in (-.51,0,.51):
        for r,z,m in [(.48,4,"Zinc"),(.406,4.018,"Tar"),(.17,4.042,"Ivory")]:
            yard.disk("Cooling fan",-w/2+.299,y,z,r,.033,m)
        for i in range(5):
            b("Guard",(-w/2+.299,y+(i-2)*.073,4.061),(.37,.017,.015),"Zinc",.005)
