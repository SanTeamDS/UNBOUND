# Riverside sky

[Kloofendal 48d Partly Cloudy (Pure Sky)](https://polyhaven.com/a/kloofendal_48d_partly_cloudy_puresky) by Greg Zaal (original) and Jarod Guest (sky edit), Poly Haven, [CC0](https://polyhaven.com/license).

[4K Radiance source](https://dl.polyhaven.org/file/ph-assets/HDRIs/hdr/4k/kloofendal_48d_partly_cloudy_puresky_4k.hdr), SHA-256 `3061C00A16ECAE748E84FD6C44C04804F539C118BB66325DB858BAD87B11BF88`.

The bundled EXR contains the upper 4096 × 1024 pixels. Conversion in Godot 4.8 uses Image.load_from_file, get_region(Rect2i(0,0,4096,1024)), convert(Image.FORMAT_RGBH), then save_exr with grayscale disabled. The sky shader maps the zenith to the top edge, bounds the captured highlight and adds the moving solar disk. It synthesizes the ground hemisphere for reflections.

G3 keeps the source EXR unchanged. Godot generates platform-specific BPTC and ASTC HDR textures with mipmaps. The desktop Mobile renderer test uses the PC texture format. Validate ASTC HDR separately on Android.
