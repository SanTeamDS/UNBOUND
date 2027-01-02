shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
// Original T12 finishes. Geometry, normal, indices and collision never displaced.
varying flat vec4 finish;
varying float view_m;
void vertex() {
	finish = CUSTOM0;
	view_m = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
}
float rect(vec2 p, vec2 lo, vec2 hi, vec2 aa) {
	vec2 x = smoothstep(lo-aa,lo+aa,p) * (1.0-smoothstep(hi-aa,hi+aa,p));
	return x.x*x.y;
}
float line1(float x, float half_width, float aa) {
	return 1.0-smoothstep(max(0.0,half_width-aa),half_width+aa,abs(fract(x+0.5)-0.5));
}
void fragment() {
	vec3 base = finish.rgb;
	int typ = int(round(finish.a*255.0));
	vec2 p = fract(UV);
	vec2 aa = clamp(fwidth(UV)*0.7,vec2(0.001),vec2(0.16));
	float lod = (1.0-smoothstep(130.0,470.0,view_m))*
		(1.0-smoothstep(0.055,0.27,max(aa.x,aa.y)));
	float fine = lod*(1.0-smoothstep(35.0,140.0,view_m));
	float sheen = 0.0;
	vec3 orig = base;
	if (typ>=13) {
		// Membrane, low-key roof panels or standing seams; no invented roof peaks.
		vec2 f=UV*(typ==13?vec2(0.32,0.55):vec2(1.3,0.43));
		float seam=line1(f.x,0.012,aa.x)+0.45*line1(f.y,0.011,aa.y);
		base *= 1.0-min(seam,1.0)*(typ==13?0.065:0.14)*fine;
	} else {
		bool glass_wall = (typ==12);
		bool has_win = (typ>=1&&typ<=6)||glass_wall;
		float sill = 0.0;
		if (typ==2 || typ==5 || typ==0) {
			float seam=max(line1(UV.x*(typ==0?0.28:1.0),0.012,aa.x),line1(UV.y*(typ==0?0.42:1.0),0.016,aa.y));
			base*=1.0-seam*fine*(typ==0?0.045:0.13);
		}
		if (typ==3 || typ==10) {
			vec2 brick=UV*vec2(9.0,26.0);
			float mortar=max(line1(brick.y,0.042,aa.y*26.0),line1(brick.x+0.5*mod(floor(brick.y),2.0),0.025,aa.x*9.0));
			base=mix(base,vec3(0.73,0.69,0.62),0.30*mortar*fine);
		} else if (typ==4||typ==11) {
			float board=line1(UV.y*13.0,0.044,aa.y*13.0);
			base*=1.0-board*0.19*fine;
		} else if (typ==6||typ==7||typ==9) {
			base*=1.0-0.12*fine*line1(UV.x*10.0,0.07,aa.x*10.0);
			if(typ==7){float door=rect(p,vec2(0.12,0.025),vec2(0.88,0.75),aa);base=mix(base,base*0.68,door*lod);}
		} else if (typ==8) {
			float band=max(line1(UV.y,0.045,aa.y),line1(UV.x*0.5,0.044,aa.x*0.5));
			base=mix(base,vec3(0.64,0.62,0.58),band*lod);
		}
		if (has_win) {
			vec2 lo=vec2(0.22,0.28);vec2 hi=vec2(0.78,0.75);
			if(typ==1||typ==4){lo.x=0.25;hi.x=0.73;hi.y=0.72;}
			if(typ==5){lo.x=0.11;hi.x=0.88;hi.y=0.83;}
			if(typ==6){lo=vec2(0.07,0.61);hi=vec2(0.92,0.84);}
			if(glass_wall){lo=vec2(0.035);hi=vec2(0.965);}
			vec2 pane_pad=(typ==4?vec2(0.043,0.038):vec2(0.028,0.024));
			float rim=rect(p,lo-pane_pad,hi+pane_pad,aa);
			float pane=rect(p,lo,hi,aa);
			float mx=(lo.x+hi.x)*0.5;
			float bar=1.0-smoothstep(0.006,0.014+aa.x,abs(p.x-mx));
			vec3 frame = (typ==1||typ==4)?mix(base,vec3(0.93,0.89,0.79),0.54):base*0.76;
			base=mix(base,frame,rim*lod);
			float room=fract(sin(dot(mod(floor(UV),vec2(71.0)),vec2(23.23,17.13)))*926.17);
			vec3 glass = mix(vec3(0.25,0.31,0.34),vec3(0.46,0.54,0.56),room*0.54+p.y*0.34);
			base=mix(base,glass,pane*lod*(1.0-bar*fine*0.85));
			sheen=pane*lod*0.28;
			sill=rect(p,vec2(lo.x-0.04,lo.y-0.065),vec2(hi.x+0.04,lo.y-0.036),aa);
			base*=1.0-sill*fine*0.16;
		}
	}
	// Existing solids extend under the slope for support. Never put another
	// row of windows into the buried/skirt portion of that same wall.
	if(typ<13){
		float plinth=1.0-smoothstep(0.055-aa.y,0.12+aa.y,UV.y);
		base=mix(base,mix(orig*0.69,vec3(0.47,0.46,0.43),0.38),plinth);
		sheen*=1.0-plinth;
	}
	ALBEDO=OUTPUT_IS_SRGB?base:pow(base,vec3(2.2));
	ROUGHNESS=0.92-sheen;
	SPECULAR=0.20+sheen;
}
