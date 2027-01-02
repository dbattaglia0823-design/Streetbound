// Race trigger polygon contract, shared with the native editor and baker.
// The center remains the route checkpoint: shape vertices are local metre
// offsets in world axes, not grid slots and not a new route center.
const EPS=1e-6;
const finite=n=>typeof n==='number'&&Number.isFinite(n);
const cross=(a,b,c)=>(b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0]);
const onSegment=(a,b,p)=>Math.abs(cross(a,b,p))<=EPS&&
  p[0]>=Math.min(a[0],b[0])-EPS&&p[0]<=Math.max(a[0],b[0])+EPS&&
  p[1]>=Math.min(a[1],b[1])-EPS&&p[1]<=Math.max(a[1],b[1])+EPS;
const intersects=(a,b,c,d)=>{
  const abC=cross(a,b,c),abD=cross(a,b,d),cdA=cross(c,d,a),cdB=cross(c,d,b);
  if(((abC>EPS&&abD< -EPS)||(abC< -EPS&&abD>EPS))&&
     ((cdA>EPS&&cdB< -EPS)||(cdA< -EPS&&cdB>EPS)))return true;
  return onSegment(a,b,c)||onSegment(a,b,d)||onSegment(c,d,a)||onSegment(c,d,b);
};
const originDistanceSquared=(a,b)=>{
  const dx=b[0]-a[0],dy=b[1]-a[1];
  const t=Math.min(1,Math.max(0,-(a[0]*dx+a[1]*dy)/(dx*dx+dy*dy)));
  const x=a[0]+dx*t,y=a[1]+dy*t;
  return x*x+y*y;
};

export function normalizeRaceShape(shape,center,width,height){
  if(!center||!finite(center.x)||!finite(center.y)||!finite(width)||!finite(height)||width<=0||height<=0)
    throw new TypeError("Race trigger center and map bounds must be finite.");
  if(!Array.isArray(shape)||shape.length<3||shape.length>32)
    throw new RangeError('Race trigger shape needs 3–32 vertices.');
  const vertices=shape.map(v=>{
    if(!Array.isArray(v)||v.length!==2||!v.every(finite))
      throw new TypeError('Every race trigger vertex must be two finite metre offsets.');
    if(v[0]*v[0]+v[1]*v[1]>3600)
      throw new RangeError('Race trigger vertices must be within 60 m of the center.');
    const x=center.x+v[0],y=center.y+v[1];
    if(x<0||y<0||x>=width||y>=height)
      throw new RangeError('Race trigger vertex lies outside the map.');
    return [v[0],v[1]];
  });
  const n=vertices.length;
  let twiceArea=0,inside=false;
  for(let i=0;i<n;i++){
    const a=vertices[i],b=vertices[(i+1)%n],c=vertices[(i+2)%n];
    const dx=b[0]-a[0],dy=b[1]-a[1];
    if(dx*dx+dy*dy<.0625)throw new RangeError('Race trigger edges must be at least 0.25 m long.');
    if(Math.abs(cross(a,b,c))<=EPS&&dx*(c[0]-b[0])+dy*(c[1]-b[1])<0)
      throw new RangeError('Race trigger edges cannot overlap or backtrack.');
    twiceArea+=a[0]*b[1]-b[0]*a[1];
    if(originDistanceSquared(a,b)<.0625)
      throw new RangeError('Race trigger center must remain at least 0.25 m inside its outline.');
    if((a[1]>0)!==(b[1]>0) && a[0]+(b[0]-a[0])*(-a[1])/(b[1]-a[1])>0)inside=!inside;
    for(let j=i+1;j<n;j++){
      if(j===i+1||i===0&&j===n-1)continue;
      if(intersects(a,b,vertices[j],vertices[(j+1)%n]))
        throw new RangeError('Race trigger boundaries cannot cross or touch themselves.');
    }
  }
  if(Math.abs(twiceArea)<2)throw new RangeError('Race trigger area must be at least 1 m².');
  if(!inside)throw new RangeError('The race checkpoint center must be inside its shape.');
  return vertices;
}

export function transformRaceShape(shape,scale,rotation){
  if(!finite(scale)||scale<=0||!finite(rotation))throw new RangeError('Enter a positive scale and finite rotation.');
  const rad=rotation*Math.PI/180,c=Math.cos(rad),s=Math.sin(rad);
  return shape.map(([x,y])=>[scale*(x*c-y*s),scale*(x*s+y*c)]);
}
export function rectangleRaceShape(width,height,rotation=0){
  if(!finite(width)||!finite(height)||width<=0||height<=0)
    throw new RangeError('Enter positive rectangle width and length.');
  return transformRaceShape([[-width/2,-height/2],[width/2,-height/2],[width/2,height/2],[-width/2,height/2]],1,rotation);
}

export function formatRaceShape(shape){
  return shape.map(v=>JSON.stringify(v)).join('\n');
}
export function parseRaceShape(text){
  // One strict JSON numeric pair per line. No coercion or silent truncation.
  try{return text.trim().split(/\r?\n/).filter(l=>l.trim()).map(line=>JSON.parse(line));}
  catch{throw new TypeError('Enter one JSON pair per line, e.g. [-6, 4].');}
}

// Draw only the currently chosen race while its editor is open.
export function drawRaceSignup(ctx,race,selected,zoom,layer='all'){
  const p=race?.signup;if(!p||(layer!=='all'&&(p.road_layer??0)!==layer))return;
  const u=1/Math.max(zoom,.001);
  ctx.save();ctx.beginPath();
  if(p.shape){p.shape.forEach(([dx,dy],i)=>i?ctx.lineTo(p.x+dx,p.y+dy):ctx.moveTo(p.x+dx,p.y+dy));ctx.closePath();}
  else ctx.arc(p.x,p.y,p.radius??8,0,Math.PI*2);
  ctx.fillStyle=selected?'#ffc46344':'#ffc46316';ctx.fill();ctx.strokeStyle='#ffd28b';ctx.lineWidth=(selected?2:1.2)*u;ctx.stroke();
  ctx.beginPath();ctx.arc(p.x,p.y,4*u,0,Math.PI*2);ctx.fillStyle='#ffd28b';ctx.fill();
  ctx.font=`${11*u}px system-ui`;ctx.lineWidth=3*u;ctx.strokeStyle='#15202a';ctx.fillStyle='#fff0c9';
  ctx.strokeText(race.name,p.x+5*u,p.y-7*u);ctx.fillText(race.name,p.x+5*u,p.y-7*u);
  if(selected){ctx.beginPath();ctx.moveTo(p.x,p.y);ctx.lineTo(race.points[0].x,race.points[0].y);ctx.setLineDash([4*u,4*u]);ctx.strokeStyle='#ffd28b88';ctx.stroke();}
  ctx.restore();
}
export function drawRaceObjectiveShapes(ctx,race,selectedIndex,zoom,layer='all'){
  if(!race?.points?.length)return;
  const u=1/Math.max(zoom,.001);
  ctx.save();
  ctx.beginPath();
  race.points.forEach((p,i)=>i?ctx.lineTo(p.x,p.y):ctx.moveTo(p.x,p.y));
  if(race.mode==='circuit')ctx.closePath();
  ctx.strokeStyle='#f6a84f99';ctx.lineWidth=1.6*u;ctx.setLineDash([7*u,5*u]);ctx.stroke();ctx.setLineDash([]);
  race.points.forEach((p,i)=>{
    if(layer!=='all'&&(p.road_layer??0)!==layer)return;
    const selected=i===selectedIndex;
    ctx.beginPath();
    if(p.shape){
      p.shape.forEach(([dx,dy],j)=>j?ctx.lineTo(p.x+dx,p.y+dy):ctx.moveTo(p.x+dx,p.y+dy));ctx.closePath();
    }else ctx.arc(p.x,p.y,i?race.checkpoint_radius??16:race.start_radius??8,0,Math.PI*2);
    ctx.fillStyle=selected?'#ffc46332':'#ffc46316';ctx.fill();
    ctx.strokeStyle=selected?'#ffcf83':'#ffc46388';ctx.lineWidth=(selected?2.3:1.3)*u;ctx.stroke();
    ctx.beginPath();ctx.arc(p.x,p.y,3*u,0,Math.PI*2);ctx.fillStyle=selected?'#ffcf83':'#ffc463';ctx.fill();
    if(selected&&p.shape)for(const [dx,dy] of p.shape){
      ctx.fillStyle='#fff0c9';ctx.fillRect(p.x+dx-2.5*u,p.y+dy-2.5*u,5*u,5*u);
    }
    ctx.font=`${11*u}px system-ui`;ctx.fillStyle='#fff0c9';ctx.strokeStyle='#15202a';ctx.lineWidth=3*u;
    const name=i===0?(race.signup?'GRID':'START'):i===race.points.length-1&&race.mode==='sprint'?'FINISH':String(i);
    ctx.strokeText(name,p.x+5*u,p.y-7*u);ctx.fillText(name,p.x+5*u,p.y-7*u);
  });
  ctx.restore();
  drawRaceSignup(ctx,race,selectedIndex===-1,zoom,layer);
}
