"""Build small collision studies in normalized sprite space without changing live hitboxes."""
from math import ceil, isfinite


def fitted(image,industrial):
    alpha=image.getchannel("A")
    w,h=alpha.size
    if industrial:
        mask=alpha.point(lambda a:int(a>=166))
        data=mask.tobytes()
        xs=[x for x in range(w) if sum(data[x::w])>=ceil(.01*h)]
        ys=[y for y in range(h) if sum(data[y*w:(y+1)*w])>=ceil(.01*w)]
        dx=dy=0
    else:
        dx,dy=ceil(w/160),ceil(h/160)
        pixels=alpha.load()
        points=[(x,y) for x in range(0,w,dx) for y in range(0,h,dy) if pixels[x,y]>=46]
        if not points:
            raise ValueError("Empty selection footprint")
        xs,ys=zip(*points)
    if not xs or not ys:
        raise ValueError("Empty collider")
    l=max(0,min(xs)-dx)/w
    r=min(w,max(xs)+dx+1)/w
    t=max(0,min(ys)-dy)/h
    b=min(h,max(ys)+dy+1)/h
    return [[l,t],[r,t],[r,b],[l,b]]


def geometry(image,kind,width,depth,override=None):
    # Optional convex components use clockwise order in image space.
    contours=[fitted(image,kind=="industrial_prop")] if override is None else override
    if not 1<=len(contours)<=8 or not (0<width<=100 and 0<depth<=100):
        raise ValueError("Invalid collision envelope")
    shapes=[]
    for ring in contours:
        if not 3<=len(ring)<=12 or any(len(p)!=2 or not all(isfinite(x) and 0<=x<=1 for x in p) for p in ring):
            raise ValueError("Invalid normalized polygon")
        for i,(x,y) in enumerate(ring):
            a,b=ring[(i+1)%len(ring)]
            for j,(c,d) in enumerate(ring):
                if j not in (i,(i+1)%len(ring)) and (a-x)*(d-y)-(b-y)*(c-x)<=1e-7:
                    raise ValueError("Degenerate or nonconvex polygon")
        vertices=[[(x-.5)*width,(.5-y)*depth,z] for z in (0,.25) for x,y in ring]
        n=len(ring)
        faces=[list(range(n)),list(reversed(range(n,2*n)))]
        for i in range(n):
            j=(i+1)%n
            faces.append([j,i,i+n,j+n])
        shapes.append(dict(normalized=ring,vertices=vertices,faces=faces))
    return shapes
