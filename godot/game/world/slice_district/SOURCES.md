# Riverside Works / Environment
Brick Wall 02, Concrete, Concrete Pavement, Aerial Asphalt 01 are photographic CC0 assets by their contributors to Poly Haven.
Official sources: https://polyhaven.com/a/brick_wall_02 · https://polyhaven.com/a/concrete · https://polyhaven.com/a/concrete_pavement · https://polyhaven.com/a/aerial_asphalt_01 · https://polyhaven.com/license
Albedo, OpenGL normals and roughness resized and encoded locally (maximum 768px / 512px). Source contributor names, URLs and integrity digests: QA/district/sources.json.
All architecture, streetscape, sign designs and foliage artwork original. Sign text rasterized with OFL fonts Barlow Condensed, Playfair Display, DM Mono; no fonts embedded.

The 512px `*_tile.png` derivatives use the corresponding bundled CC0 normal and roughness JPEGs. Normal XY is decoded in linear space before adjustment, the asphalt's median directional bias is removed, and fine aggregate is derived from its matching albedo scan. The normal Z component is reconstructed for unit length. Roughness is calibrated per surface, with a matte bias in the paver joints. Both maps use a 12px cosine correction along the wrap seam. The originals above remain the source records.

The renderer imports the normal maps as two-channel normal data and the roughness maps as linear red data, with mipmaps and both desktop and mobile VRAM formats. The roughness import references its matching normal map for roughness mip generation.
