"""Mechanical shop assemblies for the existing purchase-only slots."""
from math import sin,cos,tau,pi
from studio import solid,pipe,cyl,ring,mesh,X,Y


def chassis():
    for s in (-1,1):
        for z in (-.07,.07):
            pipe("Bent frame rail",[(s*x,y,z+h) for x,y,h in
                 [(.42,-1.95,.16),(.46,-1.31,.18),(.59,-.84,0),(.59,.95,0),(.39,1.4,.18),(.39,1.94,.18)]],.061,"Silver")
        for y in (-1.7,1.65):
            solid("Suspension perch",(s*.4,y,.24),(.28,.33,.12),"Gunmetal",.02)
            cyl("Mount",(s*.4,y,.3),.117,.069,"Red")
            cyl("Socket",(s*.4,y,.34),.051,.028,"Onyx")
        solid("Sill",(s*.596,0,0),(.118,1.92,.138),"Gunmetal")
        solid("Triangulation",(0,.08,.04),(.1,1.95,.091),"Red",.02,(0,0,s*.606))
    for y in (-1.92,-1.21,-.68,.81,1.33,1.92):
        solid("Crossmember",(0,y,.157 if abs(y)>1 else .016),(1.13 if abs(y)<1.6 else .96,.156,.19),"Cast",.018)


def bumpers():
    solid("Impact beam",(0,0,0),(1.92,.21,.219),"Gunmetal",.054)
    solid("Face plate",(0,-.112,.018),(1.47,.06,.194),"Cast",.03)
    solid("Winch opening",(0,-.149,0),(.62,.033,.094),"Onyx")
    for s in (-1,1):
        pipe("Brush guard",[(s*x,y,z) for x,y,z in [(.39,-.19,-.134),(.39,-.187,.225),(.35,-.164,.422),
              (.285,-.14,.475),(0,-.14,.475)]],.04,"Silver")
        pipe("Wing",[(s*x,-.17,z) for x,z in [(.39,.289),(.86,.305),(.95,.226),(.95,.036)]],.027,"Cast")
        solid("Recovery eye base",(s*.59,-.16,-.018),(.12,.09,.134),"Onyx")
        ring("D shackle",(s*.59,-.226,-.087),.076,.02,"Red",X)
        for x in (.43,.72,.84):
            cyl("Hex",(s*x,-.149,.062),.015,.025,"Silver",X,.002,6)
    for i in range(8):
        solid("Driving light",((i-3.5)*.078,-.16,.217),(.064,.074,.063),"Gold",.012)


def protection():
    solid("Sump guard",(0,0,0),(.94,1.12,.058),"Cast",.018)
    for s in (-1,1):
        solid("Return flange",(s*.46,0,.07),(.038,1.12,.178),"Silver",.012,(0,s*.34,0))
        solid("Load rail",(s*.314,0,.038),(.064,1.01,.056),"Gold")
        for y in (-.476,.476):
            cyl("Fastener",(s*.402,y,.034),.033,.029,"Silver",segments=6)
    for i in range(6):
        solid("Cooling slot",(0,(i-2.5)*.103,.034),(.398,.058,.012),"Onyx")
        solid("Louver",(0,(i-2.5)*.103+.03,.047),(.418,.048,.021),"Silver",.007,(-.44,0,0))
    solid("Leading lip",(0,-.608,.067),(.914,.174,.049),"Gunmetal",.018,(-.53,0,0))


def cargo():
    solid("Reinforced case",(0,0,0),(.96,.58,.51),"Gunmetal",.055)
    solid("Lid",(0,0,.218),(.98,.59,.138),"Cast",.041)
    solid("Seal",(0,0,.159),(.984,.593,.031),"Onyx")
    for i in range(6):
        solid("Flute",((i-2.5)*.106,0,.289),(.038,.43,.023),"Silver")
    for s in (-1,1):
        solid("Tie down",(s*.311,0,.019),(.071,.609,.564),"Gold",.012)
        solid("Latch",(s*.311,-.32,.127),(.108,.06,.129),"Silver",.011)
        solid("Latch tongue",(s*.311,-.355,.134),(.068,.031,.075),"Onyx")
        solid("Corner",(s*.439,-.26,-.2),(.104,.088,.117),"Cast")
        solid("Handle base",(s*.125,0,.328),(.058,.088,.089),"Cast")
    cyl("Grip",(0,0,.382),.041,.297,"Onyx",Y)
