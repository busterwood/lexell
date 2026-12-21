/* The cell runtime's extra interface: declarations only for generated cell
   programs (design/cells.md 9.5 and 11.3). gen_rtx.py appends this to
   lxlrt.h for rtx_cells.lxl only, so ordinary programs and rtx.lxl never
   see these helpers. One declaration per line, in the C subset the backend
   parses. */
lxl_slice lxllib_arena_view(int64_t h, int64_t elem);
lxl_str lxllib_arena_str_view(int64_t h);
int64_t lxllib_arena_array_new(lxl_slice xs, int64_t elem);
