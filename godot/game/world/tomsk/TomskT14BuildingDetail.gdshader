shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
// Original T14 architectural finish. No terrain/support/vertex displacement.
varying flat vec4 finish;
varying flat vec4 relief;
varying float view_m;
void vertex() {
	finish=CUSTOM0;relief=CUSTOM1;
	view_m=length((MODELVIEW_MATRIX*vec4(VERTEX,1.0)).xyz);
}
float rect(vec2 p,vec2 lo,vec2 hi,vec2 aa) {
	vec2 x=smoothstep(lo-aa,lo+aa,p)*(1.0-smoothstep(hi-aa,hi+aa,p));return x.x*x.y;
}
float line1(float x,float w,float aa) {
	return 1.0-smoothstep(max(0.0,w-aa),w+aa,abs(fract(x+0.5)-0.5));
}
float hash2(vec2 a) { return fract(sin(dot(mod(a,vec2(71.0)),vec2(23.23,17.13)))*926.17); }
vec3 relief_normal(vec3 v,vec3 normal,float h,float strength) {
	vec3 dpdx=dFdx(v);vec3 dpdy=dFdy(v);
	vec3 r1=cross(dpdy,normal);vec3 r2=cross(normal,dpdx);
	float det=dot(dpdx,r1);
	vec3 grad=sign(det)*(dFdx(h)*r1+dFdy(h)*r2);
	return normalize(abs(det)*normal-strength*grad+normal*0.0000001);
}
void fragment() {
	vec3 base=finish.rgb;
	int typ=int(round(finish.a*255.0));int variant=int(round(relief.r*255.0));
	int entrance=int(round(relief.g*255.0));int flags=int(round(relief.a*255.0));
	float seed=round(relief.b*255.0);
	bool apartments=(flags/2)%2==1;
	vec2 p=fract(UV);
	vec2 aa=clamp(fwidth(UV)*0.7,vec2(0.001),vec2(0.17));
	float lod=(1.0-smoothstep(160.0,490.0,view_m))*(1.0-smoothstep(0.055,0.27,max(aa.x,aa.y)));
	float fine=lod*(1.0-smoothstep(40.0,145.0,view_m));
	float sheen=0.0;float h=0.0;
	vec3 orig=base;
	float bay=floor(UV.x);float floor_no=floor(UV.y);
	float bay_seed=hash2(vec2(bay+seed,floor_no+seed));
	if(typ>=13) {
		// Membranes vs pitched roof sheets; actual T7 roof geometry stays unchanged.
		vec2 f=UV*(typ==13?vec2(0.39,0.53):vec2(2.35,0.52));
		float seam=line1(f.x,0.025,aa.x)+0.40*line1(f.y,0.018,aa.y);
		float panel=hash2(floor(f)+seed);
		base*=1.0-fine*(min(seam,1.0)*0.16+(panel-.5)*0.07);
		h-=min(seam,1.0)*0.014*fine;
	} else {
		bool glass_wall=(typ==12);bool has_win=(typ>=1&&typ<=6)||glass_wall;
		float trim=0.0;
		if(typ==2||typ==5||typ==0) {
			float seam=max(line1(UV.x*(typ==0?0.28:1.0),0.012,aa.x),line1(UV.y*(typ==0?0.42:1.0),0.016,aa.y));
			base*=1.0-fine*seam*(typ==0?0.045:0.15);h-=seam*fine*.009;
			if(typ==2){
				float strip=rect(p,vec2(.02,.84),vec2(.98,.96),aa);
				if(variant==1||variant==3)base=mix(base,base*.84,strip*lod*.46);
				if(variant==2||variant==4)base=mix(base,base*.82,step(.92,p.x)*lod*.44);
			}
		}
		if(typ==3||typ==10) {
			vec2 brick=UV*vec2(9.0,25.0);
			float mortar=max(line1(brick.y,.046,aa.y*25.0),line1(brick.x+.5*mod(floor(brick.y),2.0),.032,aa.x*9.0));
			float brick_rng=hash2(floor(vec2(brick.x+.5*mod(floor(brick.y),2.0),brick.y))+seed);
			base*=1.0+(brick_rng-.5)*.11*fine;
			base=mix(base,vec3(.69,.66,.59),.34*mortar*fine);h-=mortar*.009*fine;
		} else if(typ==4||typ==11) {
			float board=line1(UV.y*13.0,.046,aa.y*13.0);
			float woodgrain=line1(UV.y*67.0+.12*sin(UV.x*18.0+seed),.095,aa.y*67.0);
			base*=1.0-board*.18*fine-woodgrain*.024*fine;
			base*=1.0+(hash2(vec2(floor(UV.y*13.0)+seed,0.0))-.5)*.14*fine;h-=board*.009*fine;
		} else if(typ==6||typ==7||typ==9) {
			float sheet=line1(UV.x*10.0,.067,aa.x*10.0);base*=1.0-sheet*.15*fine;h-=sheet*.006*fine;
		} else if(typ==8) {
			float band=max(line1(UV.y,.045,aa.y),line1(UV.x*.5,.044,aa.x*.5));
			base=mix(base,vec3(.64,.62,.58),band*lod);
		}
		float doorbay=0.0;
		if(entrance==1||entrance==4)doorbay=1.0-step(.5,abs(bay));
		if(entrance==2)doorbay=1.0-step(.5,abs(mod(bay+1.0,5.0)-1.0));
		if(entrance==3||entrance==5)doorbay=1.0-step(.5,abs(mod(bay,3.0)));
		doorbay*=step(0.0,UV.y)*(1.0-step(1.0,UV.y));
		float storefront=entrance==3?step(0.0,UV.y)*(1.0-step(1.0,UV.y)):0.0;
		if(has_win){
			vec2 lo=vec2(.22,.28);vec2 hi=vec2(.78,.75);
			if(typ==1||typ==4){lo.x=variant==1?.20:.27;hi.x=variant==1?.80:.73;hi.y=variant==3?.78:.72;}
			if(typ==5){lo.x=.11;hi.x=.88;hi.y=.83;}
			if(typ==6){lo=vec2(.07,.61);hi=vec2(.92,.84);}
			if(glass_wall){lo=vec2(.035);hi=vec2(.965);}
			lo=mix(lo,vec2(.06,.12),storefront);hi=mix(hi,vec2(.94,.79),storefront);
			vec2 pad=typ==4?vec2(.053,.038):vec2(.026,.023);
			float rim=rect(p,lo-pad,hi+pad,aa)*(1.0-doorbay);
			float aperture=rect(p,lo,hi,aa)*(1.0-doorbay);
			float pane=rect(p,lo+pad*.26,hi-pad*.26,aa)*aperture;
			vec3 frame=(typ==1||typ==4)?mix(base,vec3(.91,.88,.79),.55):base*.66;
			vec3 shadow=base*.42;
			base=mix(base,shadow,rim*lod);
			base=mix(base,frame,rect(p,lo-pad*.82,hi+pad*.82,aa)*lod*(1.0-doorbay));
			float mx=(lo.x+hi.x)*.5;
			float bar=1.0-smoothstep(.011,.018+aa.x,abs(p.x-mx));
			float crossbar=1.0-smoothstep(.009,.015+aa.y,abs(p.y-mix(lo.y,hi.y,.63)));
			float mullion=max(bar,typ==4||variant==2?crossbar*.9:0.0);
			float top_glow=smoothstep(lo.y,hi.y,p.y);
			vec3 dark=vec3(.17,.24,.28);
			vec3 glass=mix(dark,vec3(.39,.50,.53),.30+.27*bay_seed+.26*top_glow);
			glass=mix(glass,vec3(.56,.60,.59),step(.77,bay_seed)*smoothstep(lo.y,hi.y,p.y)*.45);
			base=mix(base,glass,pane*lod*(1.0-mullion*fine*.95));
			sheen=pane*lod*.34;h+=rim*.006*fine-pane*.025*fine;
			float sill=rect(p,vec2(lo.x-.055,lo.y-.065),vec2(hi.x+.055,lo.y-.036),aa)*(1.0-doorbay);
			base=mix(base,frame*.77,sill*lod);h+=sill*.022*fine;
			if(typ==4){
				float mould=rect(p,vec2(lo.x-.085,hi.y+.03),vec2(hi.x+.085,hi.y+.065),aa)*(1.0-doorbay);
				float finial=rect(p,vec2(lo.x-.068,lo.y-.045),vec2(lo.x-.037,hi.y+.04),aa)*(1.0-doorbay);
				base=mix(base,frame*1.04,max(mould,finial)*fine);h+=mould*.012*fine;
			}
			// Architectural *relief* only. No walkable balcony ledge or collision mesh.
			if(apartments && !glass_wall && entrance!=3 && floor_no>=1.0 && mod(bay+float(variant),3.0)<1.0){
				float niche=rect(p,vec2(.09,.17),vec2(.91,.69),aa);
				float slab=rect(p,vec2(.055,.105),vec2(.945,.15),aa);
				float rail=rect(p,vec2(.095,.18),vec2(.905,.25),aa);
				float posts=rect(p,vec2(.10,.22),vec2(.90,.40),aa)*line1(p.x*7.0,.045,aa.x*7.0);
				base=mix(base,base*.67,niche*lod*.40);
				base=mix(base,frame*.72,max(slab,max(rail,posts))*lod*.94);
				h+=max(rail,posts)*.023*fine+slab*.032*fine-niche*.014*fine;
			}
		}
		if(doorbay>.5){
			vec2 dlo=entrance==5?vec2(.12,.02):vec2(.30,.025);
			vec2 dhi=entrance==5?vec2(.88,.81):vec2(.70,.72);
			if(entrance==2||entrance==4){dlo.x=.19;dhi.x=.81;}
			float frame=rect(p,dlo-vec2(.036,.012),dhi+vec2(.036,.041),aa);
			float door=rect(p,dlo,dhi,aa);
			float panel=rect(p,dlo+vec2(.055,.095),dhi-vec2(.055,.08),aa);
			vec3 leaf=entrance==5?base*.7:mix(base*.47,vec3(.18,.22,.21),.55);
			base=mix(base,base*.53,frame*lod);
			base=mix(base,leaf,door*lod);
			base=mix(base,leaf*1.27,panel*fine*.54);
			float handle=rect(p,vec2(.61,.35),vec2(.64,.39),aa)*(1.0-step(4.5,float(entrance)));
			base=mix(base,vec3(.57,.53,.42),handle*fine);
			float lintel=rect(p,vec2(dlo.x-.075,dhi.y+.047),vec2(dhi.x+.075,dhi.y+.081),aa);
			base=mix(base,orig*.70,lintel*lod);h+=lintel*.025*fine-door*.034*fine;
			if(entrance==5){float bands=line1(p.y*8.0,.04,aa.y*8.0)*door;base*=1.0-bands*fine*.21;}
		}
		float plinth=1.0-smoothstep(.055-aa.y,.135+aa.y,UV.y);
		float block=max(line1(UV.x*2.0,.016,aa.x),line1(UV.y*6.0,.025,aa.y));
		vec3 footing=mix(orig*.65,vec3(.47,.46,.43),.40)*(1.0-block*.13*fine);
		base=mix(base,footing,plinth*(1.0-doorbay*.96));sheen*=1.0-plinth;
	}
	// Very close plaster grain. No stochastic frame dependence, reduced at distance.
	float texel=hash2(floor(UV*vec2(119.,97.))+vec2(seed));
	base*=1.0+(texel-.5)*.034*fine;
	NORMAL=relief_normal(VERTEX,NORMAL,h,1.0);
	ALBEDO=OUTPUT_IS_SRGB?base:pow(clamp(base,vec3(0.0),vec3(1.0)),vec3(2.2));
	ROUGHNESS=.90-sheen;SPECULAR=.22+sheen;
}
