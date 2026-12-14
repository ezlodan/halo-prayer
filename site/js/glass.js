/* Halo demo: the iPhone's glass, ported from ios/HaloPhone/Glass.metal to WebGL2. The sky is
   drawn on a 2D canvas (StarSky) and seen through the glass, as the app's layerEffect does. */
'use strict';
(function () {
  const H = window.Halo;

  const VS = `#version 300 es
void main(){vec2 p=vec2((gl_VertexID<<1)&2,gl_VertexID&2);gl_Position=vec4(p*2.-1.,0.,1.);}`;

  const COMMON = `#version 300 es
precision highp float;
uniform sampler2D sky;uniform vec2 size;uniform float dpr;
out vec4 frag;
vec3 look(vec2 p){return texture(sky,p/size).rgb;}
float grain(vec2 p){return(fract(sin(dot(mod(floor(p*3.),4096.),vec2(12.9898,78.233)))*43758.5453)-.5)/255.;}
vec3 throughGlass(vec2 seen,vec2 o,float depth,float bevel,float bend,float glint){
  float x=clamp(1.-depth/bevel,0.,1.),k=1.-sqrt(max(0.,1.-x*x));
  vec2 push=-o*bend*k,fringe=-o*bend*.08*k*x;
  vec3 col=vec3(look(seen+push-fringe).r,look(seen+push).g,look(seen+push+fringe).b);
  float facing=dot(o,normalize(vec2(.5,-.86)));
  float lit=(.16+.84*pow(max(facing,0.),3.)+.42*pow(max(-facing,0.),4.))*glint;
  col*=1.-.22*x*x*(1.-.6*lit);
  col+=.16*lit*x*x*x;
  float line=1.-smoothstep(.5+.9*lit,1.3+1.5*lit,depth);
  vec3 edge=vec3(1.)-vec3(.10,.04,0.)*(1.-facing);
  return col+edge*line*(.12+.88*lit);
}
vec2 here(){return vec2(gl_FragCoord.x/dpr,size.y-gl_FragCoord.y/dpr);}
`;

  // tasbihGlass: the water and its falling beads.
  const TASBIH = COMMON + `
uniform float close;uniform vec3 light;
uniform float heights[81];uniform vec3 drops[16];uniform int dropCount;
float field(vec2 p){
  float f=clamp(p.x/size.x,0.,1.)*80.;int i=min(int(f),79);float u=f-float(i);
  float a=heights[max(i-1,0)],b=heights[i],c=heights[i+1],e=heights[min(i+2,80)];
  float y=b+.5*u*(c-a+u*(2.*a-5.*b+4.*c-e+u*(3.*(b-c)+e-a)));
  float v=p.y-y;
  for(int k=0;k<16;k++){
    if(k>=dropCount)break;
    if(drops[k].z<=0.)continue;
    float q=drops[k].z-length(p-drops[k].xy),w=clamp(.5+.5*(v-q)/14.,0.,1.);
    v=mix(q,v,w)+14.*w*(1.-w);
  }
  return v;
}
void main(){
  vec2 pos=here();
  float depth=field(pos),warm=close*close*close;
  vec3 behind=look(pos)+grain(pos);
  behind+=light*warm*.22*exp(min(depth,0.)/34.);
  if(depth<-1.){frag=vec4(behind,1.);return;}
  vec2 g=vec2(field(pos+vec2(1,0))-field(pos-vec2(1,0)),field(pos+vec2(0,1))-field(pos-vec2(0,1)))/2.;
  float steep=max(length(g),.05);vec2 o=-g/steep;depth/=max(steep,.6);
  float bevel=46.,bend=64.;
  for(int k=0;k<16;k++){if(k>=dropCount)break;float r=drops[k].z;if(r>0.&&length(pos-drops[k].xy)<r+1.){bevel=r;bend=r*1.7;}}
  float at=(pos.x/size.x-.66)/.34,glint=.22+.78*exp(-at*at);
  vec3 col=throughGlass(mix(pos,vec2(size.x*.5,pos.y+18.),.1),o,max(depth,0.),bevel,bend,bevel<40.?1.:glint);
  float wide=(pos.x/size.x-.6)/.42,from=depth/84.;
  float pool=(.3+.7*exp(-wide*wide))*exp(-from*from);
  col+=light*((.24+.28*warm)*pool+.035)+grain(pos);
  frag=vec4(mix(behind,min(col,vec3(1.)),smoothstep(-.6,.6,depth)),1.);
}`;

  // qiblaLens: one drop of glass that grows a lobe towards the Kaaba.
  const QIBLA = COMMON + `
uniform vec2 centre;uniform float R,angle,grow,sway,t,close;uniform vec3 light;
float living(vec2 p){
  float along=clamp(p.y/R,0.,1.);
  p.x-=sway*grow*2.*R*along*along;
  float turn=atan(p.x,p.y),h=.5+.5*cos(turn);
  float n=mix(3.,12.,clamp(grow/.6,0.,1.)),lobe=pow(max(h,1e-4),n);
  float reach=grow*(1.+.05*sin(t*1.5));
  float still=.010*sin(2.*turn+t*.7)+.007*sin(3.*turn-t*1.1);
  float r=R*(1.+reach*lobe+still);
  float slope=-.5*n*R*reach*sin(turn)*lobe/max(h,1e-2)/r;
  return(length(p)-r)/sqrt(1.+slope*slope);
}
void main(){
  vec2 pos=here();
  vec2 to=vec2(sin(angle),-cos(angle)),side=vec2(-to.y,to.x);
  vec2 d=pos-centre,p=vec2(dot(d,side),dot(d,to));
  float depth=-living(p);
  vec3 sk=look(pos)+grain(pos);
  float warm=close*close*close;
  sk+=light*warm*.30*exp(min(depth,0.)/(R*.42));
  if(depth<-1.){frag=vec4(sk,1.);return;}
  vec2 g=vec2(living(p+vec2(.5,0))-living(p-vec2(.5,0)),living(p+vec2(0,.5))-living(p-vec2(0,.5)));
  vec2 o=normalize(g+vec2(0.,1e-5));
  vec3 col=throughGlass(centre+d*.84,side*o.x+to*o.y,max(depth,0.),R*.42,R*.38,1.);
  float from=length(p-vec2(sway*grow*2.*R,R*(.92+grow)))/(R*.95);
  col+=light*(.24+.5*warm)*exp(-from*from)+light*.035;
  frag=vec4(mix(sk,min(col,vec3(1.)),smoothstep(-.6,.6,depth)),1.);
}`;

  // moon: NASA's map of the near side on a sphere, lit as it waxes.
  const MOON = COMMON + `
uniform sampler2D map;uniform vec2 centre;uniform float R,lit;
void main(){
  vec2 pos=here();
  vec3 sk=look(pos);
  vec2 d=(pos-centre)/R;
  float r=length(d),px=1./(3.*R);
  float c=2.*lit-1.,s=sqrt(max(0.,1.-c*c));
  vec2 lean=vec2(cos(.22),-sin(.22));
  vec3 sun=vec3(lean*s,c);
  float sd=r>.001?dot(d,lean)/max(r,1.):0.;
  float near=mix(pow(clamp(.5+.5*sd,0.,1.),1.6),1.,pow(clamp(c,0.,1.),8.));
  float out_=max(r-1.,0.);
  vec3 rgb=vec3(.80,.86,1.)*lit*near*(.15*exp(-out_*7.)+.09*exp(-out_*2.6));
  float alpha=max(rgb.r,max(rgb.g,rgb.b));
  if(r<1.+2.*px){
    vec2 q=r>.999?d/r*.999:d;
    vec3 n=vec3(q,sqrt(max(0.,1.-dot(q,q))));
    vec2 uv=vec2(atan(n.x,n.z),asin(n.y))/3.14159265+.5;
    float ground=texture(map,uv).r;
    ground=mix(.30,1.,smoothstep(.30,.92,ground));
    float up=dot(n,sun);
    float shade=clamp(2.*up/max(up+n.z,.001),0.,1.)*.55+clamp(up,0.,1.)*.45;
    shade*=smoothstep(-.01,.16,up);
    float cover=(1.-smoothstep(1.-2.*px,1.+px,r))*smoothstep(0.,.22,shade);
    rgb=mix(rgb,ground*vec3(1.,.985,.96)*shade,cover);
    alpha=mix(alpha,1.,cover);
  }
  rgb+=grain(pos)*alpha;
  frag=vec4(sk*(1.-clamp(alpha,0.,1.))+clamp(rgb,0.,1.),1.);
}`;

  class Lens {
    constructor(canvas, fs, uniforms) {
      this.cv = canvas;
      const gl = (this.gl = canvas.getContext('webgl2', { alpha: false, antialias: false, premultipliedAlpha: false }));
      this.fs = fs; this.names = uniforms;
      if (gl) {
        this.build();
        canvas.addEventListener('webglcontextlost', (e) => { e.preventDefault(); this.U = null; });
        canvas.addEventListener('webglcontextrestored', () => this.build());
      }
    }
    build() {
      const gl = this.gl, p = gl.createProgram();
      for (const [k, src] of [[gl.VERTEX_SHADER, VS], [gl.FRAGMENT_SHADER, this.fs]]) {
        const s = gl.createShader(k); gl.shaderSource(s, src); gl.compileShader(s);
        if (!gl.getShaderParameter(s, gl.COMPILE_STATUS) && !gl.isContextLost()) console.error('Halo glass:', gl.getShaderInfoLog(s));
        gl.attachShader(p, s);
      }
      gl.linkProgram(p);
      if (!gl.getProgramParameter(p, gl.LINK_STATUS)) { this.U = null; return; }
      gl.useProgram(p); gl.bindVertexArray(gl.createVertexArray());
      const tex = () => {
        const t = gl.createTexture(); gl.bindTexture(gl.TEXTURE_2D, t);
        for (const [k, v] of [[gl.TEXTURE_MIN_FILTER, gl.LINEAR], [gl.TEXTURE_MAG_FILTER, gl.LINEAR], [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE], [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE]]) gl.texParameteri(gl.TEXTURE_2D, k, v);
        return t;
      };
      gl.activeTexture(gl.TEXTURE1); this.mapTex = tex();
      gl.activeTexture(gl.TEXTURE0); this.skyTex = tex();
      this.U = {};
      for (const k of ['sky', 'map', 'size', 'dpr', ...this.names]) this.U[k] = gl.getUniformLocation(p, k);
      gl.uniform1i(this.U.sky, 0); if (this.U.map) gl.uniform1i(this.U.map, 1);
      if (this.image) this.setMap(this.image);
    }
    setMap(img) {
      this.image = img; const gl = this.gl; if (!gl || !this.U) return;
      gl.activeTexture(gl.TEXTURE1); gl.bindTexture(gl.TEXTURE_2D, this.mapTex);
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, img);
      gl.activeTexture(gl.TEXTURE0);
    }
    get ok() { return !!(this.gl && this.U); }
    draw(sky, w, h, set) {
      const gl = this.gl; if (!this.ok) return false;
      gl.viewport(0, 0, this.cv.width, this.cv.height);
      gl.activeTexture(gl.TEXTURE0); gl.bindTexture(gl.TEXTURE_2D, this.skyTex);
      gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, sky);
      gl.uniform2f(this.U.size, w, h); gl.uniform1f(this.U.dpr, this.cv.width / w);
      set(gl, this.U);
      gl.drawArrays(gl.TRIANGLES, 0, 3);
      return true;
    }
  }
  H.Lens = Lens;
  H.SHADERS = { TASBIH, QIBLA, MOON };

  /* StarSky (ios/PhoneShared/StarSky.swift): 520 seeded stars that turn with the heading. */
  const STARS = (() => {
    const r = new H.Random(41);
    return Array.from({ length: 520 }, () => {
      const big = r.next();
      return { angle: r.next() * 2 * Math.PI, far: Math.sqrt(r.next()), size: 0.8 + 1.5 * Math.pow(big, 5), light: 0.2 + 0.75 * big * big, speed: 0.5 + 1.4 * r.next(), phase: r.next() * 6.3 };
    });
  })();
  H.drawStarSky = function (ctx, w, h, pal, t, heading = 0) {
    const low = H.mixRGB(pal.skyTop, pal.skyBottom, 0.5);
    const g = ctx.createLinearGradient(0, 0, 0, h);
    g.addColorStop(0, '#000'); g.addColorStop(0.5, H.css(H.mixRGB([0, 0, 0], low, 0.16))); g.addColorStop(1, H.css(H.mixRGB([0, 0, 0], low, 0.42)));
    ctx.fillStyle = g; ctx.fillRect(0, 0, w, h);
    const cx = w / 2, cy = h * 0.42, spin = (-heading * Math.PI) / 180, span = Math.hypot(w, h) * 0.62;
    ctx.fillStyle = '#fff';
    for (const s of STARS) {
      const a = s.angle + spin, d = s.far * span, x = cx + Math.cos(a) * d, y = cy + Math.sin(a) * d;
      if (x < -3 || x > w + 3 || y < -3 || y > h + 3) continue;
      ctx.globalAlpha = s.light * (0.72 + 0.28 * Math.sin((H.reduced ? 0 : t) * s.speed + s.phase));
      ctx.beginPath(); ctx.arc(x, y, s.size / 2, 0, Math.PI * 2); ctx.fill();
    }
    ctx.globalAlpha = 1;
  };

  // QiblaColour: the light's colour as you near the Kaaba, or the hundred.
  H.qiblaColour = function (c) {
    const s = [[0, 0x6e9bff], [0.6, 0xa487ff], [0.85, 0xff9a8e], [1, 0xffb65c]], x = H.clamp(c);
    let i = 0; while (i < 2 && x > s[i + 1][0]) i++;
    const f = (x - s[i][0]) / (s[i + 1][0] - s[i][0]);
    return H.mixRGB(H.hex(s[i][1]), H.hex(s[i + 1][1]), f * f * (3 - 2 * f));
  };
})();
