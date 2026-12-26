#include <metal_stdlib>
using namespace metal;

// De draairing met ontspanknop. Alles wordt per beeldpunt belicht vanuit een hoogteprofiel:
// gekartelde rand, gedraaid aluminium en een keramische dop (of een kom, in de editor).
// p: middelpunt 0, straal van de ring 1, y omlaag, zoals SwiftUI.
constant float PI=3.14159265f;
static float ss(float a,float b,float x){return smoothstep(a,b,x);}
static float hash(float2 p){p=fract(p*float2(123.34f,456.21f));p+=dot(p,p+45.32f);return fract(p.x*p.y);}
static float vnoise(float x){float i=floor(x),f=fract(x);return mix(hash(float2(i,3.f)),hash(float2(i+1.f,3.f)),f*f*(3.f-2.f*f));}
// Kartel: rechte tanden met een vlakke kop.
static float knurl(float a){float t=abs(fract(a*84.f/(2.f*PI))-.5f)*2.f;return ss(.18f,.62f,t);}
static float relief(float2 p,float ang,float press,float cup){
  float r=length(p),a=atan2(p.y,p.x)-ang;
  float h=0.f;
  // Uitsparing in de plaat
  h=mix(h,-.09f,ss(1.045f,1.02f,r));
  // Ring: kartelrand met afgeschuinde bovenkant
  float edge=ss(1.0f,.955f,r);
  float ring=mix(-.09f,.12f+.05f*ss(.97f,.9f,r),edge);
  ring-=.045f*(1.f-knurl(a))*ss(.855f,.885f,r)*edge;
  ring-=.05f*(ss(.862f,.85f,r)-ss(.84f,.828f,r));        // groef tussen kartel en vlak
  ring=mix(ring,-.12f,ss(.665f,.64f,r));
  h=mix(h,ring,ss(1.012f,1.0f,r));
  // Dop
  float cap=.17f-press*.11f;
  float rc=r/.6f;
  float dome=cap-.10f*pow(clamp(rc,0.f,1.f),10.f)-.055f*(1.f-rc*rc);
  dome=mix(dome,-.10f-.02f*(1.f-rc*rc),cup);
  h=mix(h,dome,ss(.606f,.594f,r));
  return h;
}
static float3 env(float3 d,float2 tilt){
  d.xy+=tilt;
  float up=-d.y;
  float3 c=mix(float3(.018f,.019f,.022f),float3(.10f,.105f,.115f),ss(-.7f,.9f,up));
  // Grote lichtbak boven, smalle strook links, zwakke reflectie onder
  c+=float3(1.0f,.985f,.95f)*1.5f*ss(.16f,.42f,up)*ss(.95f,.72f,up)*ss(.62f,.4f,abs(d.x+.05f));
  c+=float3(.75f,.85f,1.f)*.35f*ss(.10f,.02f,abs(d.x+.78f))*ss(.7f,.3f,abs(d.y));
  c+=float3(1.f,.9f,.8f)*.12f*ss(.35f,.7f,-up)*ss(.6f,.2f,abs(d.x-.2f));
  return c;
}
static float4 shade(float2 p,float px,float ang,float press,float cup){
  const float2 tilt=float2(0.f);
  float e=max(px,.0035f);
  float h=relief(p,ang,press,cup);
  float2 g=float2(relief(p+float2(e,0),ang,press,cup)-relief(p-float2(e,0),ang,press,cup),
              relief(p+float2(0,e),ang,press,cup)-relief(p-float2(0,e),ang,press,cup))/(2.f*e);
  float3 n=normalize(float3(-g,1.f));
  float r=length(p),a=atan2(p.y,p.x);
  // Schaduw en omgevingsschaduw langs de lichtrichting
  float2 l=normalize(float2(-.25f,-1.f)+tilt);
  float sh=1.f,ao=0.f;
  for(int i=1;i<=12;i++){float t=float(i)*.018f;sh=min(sh,1.f-clamp((relief(p+l*t,ang,press,cup)-h-t*1.25f)*14.f,0.f,1.f));}
  for(int i=0;i<8;i++){float b=float(i)*PI/4.f;ao+=clamp((relief(p+float2(cos(b),sin(b))*.045f,ang,press,cup)-h)*5.f,0.f,1.f);}
  ao=1.f-ao/8.f*.85f;
  float dif=max(dot(n,normalize(float3(l*.9f,1.f))),0.f);
  float3 R=float3(2.f*n.z*n.xy,2.f*n.z*n.z-1.f);
  float3 col;float cover=ss(1.05f,1.035f,r);
  if(r<.6f){ // Keramiek
    float3 base=float3(.86f,.835f,.78f);
    float f=.04f+.96f*pow(1.f-n.z,5.f);
    col=base*(dif*.78f*mix(.35f,1.f,sh)+.16f)+env(R,tilt)*(f*1.2f+.05f);
    col*=1.f-.10f*press;
    float3 pit=float3(.012f,.0122f,.0135f)*(.6f+dif)+env(R,tilt)*.035f;
    col=mix(col,pit,cup);
  } else if(r<1.01f){ // Geanodiseerd aluminium
    float flatTop=ss(.655f,.672f,r)*ss(.832f,.822f,r);
    // Gedraaid oppervlak: fijne concentrische groeven geven het waaierlicht
    float2 T=float2(-sin(a),cos(a));
    float3 H=normalize(float3(l*.75f,1.f)+float3(0,0,1.f));
    float3 H2=normalize(float3(-l.x*.9f+.25f,.75f,1.f)+float3(0,0,1.f));
    float k=dot(T,H.xy),k2=dot(T,H2.xy);
    float line=.75f+.5f*vnoise(r*430.f);
    float fan=exp(-k*k*45.f)*.52f*line+exp(-k2*k2*80.f)*.17f*line+.03f;
    float3 matte=float3(.030f,.031f,.034f)*(dif*1.6f*sh+.35f)+env(R,tilt)*.34f;
    col=mix(matte,float3(.95f,.97f,1.f)*fan+float3(.012f),flatTop);
    col*=mix(.45f,1.f,sh);
  } else { col=float3(.010f,.0105f,.012f); }
  col*=ao;
  col=pow(clamp(col/(1.f+max(col-0.8f,0.f)*.5f),0.f,1.f),float3(1.f/2.2f));
  col+=(hash(p*911.f)-.5f)*.012f;
  return float4(col,1.f)*cover;
}

[[ stitchable ]] half4 ring(float2 position, half4 color, float2 size, float scale, float angle, float press, float cup) {
    // 1,06: rand voor de uitsparing in de behuizing.
    float unit = size.x * 0.5f / 1.06f, px = 1.0f / (unit * scale);
    float2 p = (position - size * 0.5f) / unit;
    if (length(p) > 1.055f) return half4(0);
    float4 sum = 0;
    for (int i = 0; i < 4; i++) {
        float2 offset = (float2(i % 2, i / 2) - 0.5f) * 0.5f * px;
        sum += shade(p + offset, px, angle, press, cup);
    }
    return half4(sum * 0.25f);
}
