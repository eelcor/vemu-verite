#!/usr/bin/env python3
"""Herstelt fouten in zSST (Voodoo 1, Apache-2.0) zonder die bron te wijzigen of mee te leveren.

Gebruik: python3 pc/zsst_herstel.py <map zSST> <uitvoermap>   schrijft de herstelde bestanden (HERSTEL hieronder) in <uitvoermap>
quartus.py, bouw.sh, bouw_dos.sh en tests/voodoo_test.py doen dit zelf.

1. sst1_fbi.sv: bij het beeldvenster (lfbMode) was "voorste" altijd geheugenbeeld 0 en "achterste" altijd beeld 1. Bij driehoeken betekenen ze het zichtbare en
het verborgen beeld, en die wisselen bij elke swapbufferCMD. Glide meet de grootte van het textuurgeheugen door een punt in het voorste beeld te tekenen
en dat via het venster terug te lezen. Na een oneven aantal wissels kwam dat uit het verkeerde beeld: Glide nam een onzinnige maat en bleef daarna
eindeloos textuurblokken afdrukken (GLQuake voor de tweede keer starten, zie ronde 45 in SPEC_NOTES.md).

2. sst1_tmu_front_staged.sv: de keuze van het textuurniveau (LOD). Niveau = log2(helling van S en T per punt) - log2(1/W) + bijstelling. De helling staat er in het
kwadraat, dus haar log2 moet door 2; er stond een deling door 4. En 1/W = 1,0 staat op bit 30, niet op 29. Samen koos de chip bij gewone muren en vloeren een
textuur die ongeveer een niveau te klein is, dus vaag. MAME deelt ook door 2 en telt niets bij 1/W = 1,0 [B]. Zie ronde 48.

3. Dezelfde berekening nam de helling van S/W, zonder af te trekken wat daarvan door de afstand komt. Daardoor waren vloeren dichtbij vaag. pc/voodoo_lod.sv berekent het
niveau nu na de deling; hier alleen de aansluitingen: 1/W-hellingen mee met elk punt, S en T zonder overloop naar buiten, en S en T vier klokken later. Zie ronde 49.

4. Na een beeldwissel die op de terugslag wacht, tekende zSST meteen door: in het beeld dat nog getoond moest worden. Dat gaf gescheurde beelden. Tekenen wacht nu tot de
wissel gedaan is, zoals bij een Voodoo met twee beelden. Zie ronde 50.

sst1_frontend.sv: kwam er een rechtstreekse schrijfactie (fbiInit en dergelijke) binnen op de klok waarop de rij er ook een afleverde, dan ging die uit de rij verloren.
Nu wacht de rij dan één klok. Zie ronde 57.

5. sst1_fbi.sv: hij zoekt op elke lijn vanaf de linkerrand van het omhullende vlak naar de driehoek, een punt per klok. Dat was in GLQuake meer dan de helft van alle stappen.
Ligt een punt buiten een zijde, en ligt het punt acht verder ook buiten diezelfde zijde, dan liggen de punten ertussen er ook buiten: een zijde is recht. Dan gaat hij nu
acht punten verder. Het beeld blijft gelijk. Zie ronde 59. Met ZONDER_SPRONG=1 in de omgeving blijft dit weg, om te vergelijken (tests/voodoo2_test.py --sprong).

Met VOODOO2=1 in de omgeving (of TWEE = True) komt daar HERSTEL2 bij: geen fouten, maar wat een Voodoo 2 meer heeft. De registers van de tweede textuureenheid
(chipkeuze bit 2), zijn eigen S, T en 1/W per punt, pc/voodoo2_tmus.sv op de plaats van de ene eenheid, en beeldregels per 32 punten. Zie ronde 57.
"""
import os, sys
# rekent uit de drie zijden (edge_*) en hun helling in x (per punt 16 x het verschil in y) of er acht punten overgeslagen kunnen worden
SPRONG = """        ver_ab = edge_ab + (38'(by) - 38'(ay)) * 128;             // dezelfde zijden, acht punten verder
        ver_bc = edge_bc + (38'(cy) - 38'(by)) * 128;
        ver_ca = edge_ca + (38'(ay) - 38'(cy)) * 128;
        sprong = triangle_negative ? (edge_ab < 0 && ver_ab < 0) || (edge_bc < 0 && ver_bc < 0) || (edge_ca < 0 && ver_ca < 0) :
                                     (edge_ab > 0 && ver_ab > 0) || (edge_bc > 0 && ver_bc > 0) || (edge_ca > 0 && ver_ca > 0);
"""
HERSTEL_SPRONG = {"fbi/sst1_fbi.sv": [
    ("    logic triangle_inside;\n", "    logic triangle_inside;\n    logic signed [37:0] ver_ab, ver_bc, ver_ca;    // herstel: lege punten overslaan\n    logic sprong;\n"),
    ("                          (edge_ab <= 0 && edge_bc <= 0 && edge_ca <= 0);\n", "                          (edge_ab <= 0 && edge_bc <= 0 && edge_ca <= 0);\n" + SPRONG),
    ("                            raster_x <= raster_x + 1'b1;\n                            if (stream_pixel_eligible)\n",
     "                            raster_x <= raster_x + (sprong ? 17'sd8 : 17'sd1);\n                            if (stream_pixel_eligible)\n"),
]}
HERSTEL = {"fbi/sst1_fbi.sv": [
    ("                            case (lfb.state.lfb_mode[7:6])\n                                2'd1: lfb_read_address <=\n",
     "                            case (lfb.state.lfb_mode[7] ? 2'd2 : {1'b0, lfb.state.lfb_mode[6] ^ displayed_buffer[0]})  // herstel: wisselt mee\n                                2'd1: lfb_read_address <=\n"),
    ("                                (lfb.state.lfb_mode[5:4] == 2'd1 ?\n",
     "                                ((lfb.state.lfb_mode[5:4] == 2'd1) != displayed_buffer[0] ?  // herstel: wisselt mee\n"),
    ("        texture_sample.state = work;\n",
     "        texture_sample.dwdx = work.triangle_parameters[21];    // herstel: voor het textuurniveau\n"
     "        texture_sample.dwdy = work.triangle_parameters[29];\n        texture_sample.state = work;\n"),
], "sst1_device.sv": [
    ("(fbi_render_cmd_ready && tmu_idle &&\n", "(fbi_render_cmd_ready && tmu_idle && swaps_pending == 0 &&    // herstel: tekenen wacht op de wissel\n"),
    ("                                  tmu_idle && memory_writes_idle;\n    assign fbi_lfb", "                                  tmu_idle && memory_writes_idle && swaps_pending == 0;\n    assign fbi_lfb"),
    ("    assign lfb_cmd_ready = fbi_lfb_cmd_ready && tmu_idle;\n", "    assign lfb_cmd_ready = fbi_lfb_cmd_ready && tmu_idle && swaps_pending == 0;\n"),
    ("    assign fbi_lfb_cmd_valid = lfb_cmd_valid && tmu_idle;\n", "    assign fbi_lfb_cmd_valid = lfb_cmd_valid && tmu_idle && swaps_pending == 0;\n"),
], "sst1_pkg.sv": [
    ("        logic signed [31:0] dtdy;\n", "        logic signed [31:0] dtdy;\n        logic signed [31:0] dwdx, dwdy;    // herstel: voor het textuurniveau\n"),
], "tmu/sst1_tmu.sv": [
    ("    logic [ROB_BITS-1:0] front_id_pipe [0:3];\n",
     "    logic [ROB_BITS-1:0] front_id_pipe [0:3], lod_id [0:3];    // herstel: het textuurniveau komt uit pc/voodoo_lod.sv, vier klokken na de deling\n"
     "    logic deel_done, deel_nul; logic signed [17:0] deel_s, deel_t; logic signed [23:0] deel_sw, deel_tw; logic signed [15:0] deel_diepte; logic [1:0] deel_rooster; logic [36:0] lod_st [0:3];\n"
     "    always_ff @(posedge clk) begin\n"
     "        lod_id[0] <= front_id_pipe[3]; lod_st[0] <= {deel_nul, deel_s, deel_t}; for (int l = 1; l < 4; l++) begin lod_id[l] <= lod_id[l-1]; lod_st[l] <= lod_st[l-1]; end end\n"
     "    assign {front_clamp_to_zero, front_s, front_t} = lod_st[3];\n"
     "    voodoo_lod niveau (.clk, .reset_n, .dsdx(sample.dsdx), .dtdx(sample.dtdx), .dsdy(sample.dsdy), .dtdy(sample.dtdy), .dwdx(sample.dwdx), .dwdy(sample.dwdy),\n"
     "        .door(deel_done), .s(deel_sw), .t(deel_tw), .diepte(deel_diepte), .rooster(deel_rooster), .mode(active_tmu_state[0]), .tlod(active_tmu_state[1]),\n"
     "        .klaar(front_done), .lod(front_lod), .laag(front_lod_level), .vergroot(front_magnification));\n"),
    (".busy(front_busy), .done(front_done),\n", ".busy(front_busy), .done(deel_done),\n"),
    ("        .tex_s(front_s), .tex_t(front_t), .lod(front_lod),\n        .lod_level(front_lod_level), .magnification(front_magnification),\n        .clamp_to_zero(front_clamp_to_zero)\n    );\n\n    assign front",
     "        .tex_s(deel_s), .tex_t(deel_t), .lod(), .lod_level(), .magnification(), .clamp_to_zero(deel_nul),\n"
     "        .tex_sw(deel_sw), .tex_tw(deel_tw), .diepte(deel_diepte), .rooster(deel_rooster)\n    );\n\n    assign front"),
    ("    assign front_output_id = front_id_pipe[3];\n", "    assign front_output_id = lod_id[3];\n"),
], "tmu/sst1_tmu_front_staged.sv": [
    ("    output logic               clamp_to_zero\n);", "    output logic               clamp_to_zero,\n    output logic signed [23:0] tex_sw, tex_tw,    // herstel: voor pc/voodoo_lod.sv\n"
     "    output logic signed [15:0] diepte,\n    output logic [1:0]         rooster\n);"),
    ("            if (valid_pipe[2]) begin\n",
     "            if (valid_pipe[2]) begin\n                diepte <= p2_perspective_lod; rooster <= p2_lod_dither;\n"
     "                tex_sw <= p2_mode[0] ? 24'(p2_rounded_s >>> p2_q_msb) : 24'sd0; tex_tw <= p2_mode[0] ? 24'(p2_rounded_t >>> p2_q_msb) : 24'sd0;\n"),
    ("                        16'sd9216) >>> 2;\n", "                        16'sd9216) >>> 1;    // herstel: de wortel van het kwadraat\n"),
    ("$signed({1'b0, 7'd29, 8'd0}) -\n", "$signed({1'b0, 7'd30, 8'd0}) -    // herstel: 1/W is 2.30\n"),
], "frontend/sst1_frontend.sv": [
    ("    assign fifo_pop_ready = fifo_pop_valid && pop_allowed &&\n",
     "    assign fifo_pop_ready = fifo_pop_valid && pop_allowed && !direct_write_valid &&      // herstel: er is maar een schrijfpoort\n"),
]}
HERSTEL2 = {"sst1_pkg.sv": [
    ("        logic [8:0][31:0] tmu_state;\n", "        logic [8:0][31:0] tmu_state;\n        logic [8:0][31:0] tmu1_state;      // de tweede textuureenheid\n        logic [8:0][63:0] stw1;            // zijn S, T, 1/W: begin, per x, per y\n"),
    ("        logic [7:0]          other_alpha;\n", "        logic [7:0]          other_alpha;\n        logic signed [63:0]  s1, t1, w1;   // voor de tweede textuureenheid\n"),
    ("        logic        table_write;\n", "        logic        table_write;\n        logic [1:0]  tmu;                  // voor welke textuureenheid\n"),
], "frontend/sst1_regfile.sv": [
    ("    input  logic                          write_valid,\n", "    input  logic                          write_valid,\n    input  logic                          voor0, voor1,    // eerste en tweede textuureenheid; voor0 ook de rest van de chip\n"),
    ("            if (write_valid) begin\n", "            if (write_valid && voor1) begin\n"
     "                for (state_index = 0; state_index < 30; state_index = state_index + 1)\n"
     "                    if (write_address == 12'h008 + 12'(state_index * 4) && stw_slot(state_index) >= 0)\n"
     "                        render_state.stw1[stw_slot(state_index)] <= write_extended_valid ? write_extended_data : 64'($signed(write_data));\n"
     "                for (state_index = 0; state_index < 9; state_index = state_index + 1)\n"
     "                    if (write_address == 12'h300 + 12'(state_index * 4))\n"
     "                        render_state.tmu1_state[state_index] <= merge_bytes(render_state.tmu1_state[state_index], write_data, write_byte_enable);\n"
     "            end\n            if (write_valid && voor0) begin\n"),
], "frontend/sst1_frontend.sv": [
    ("        .write_valid(regfile_write_valid),\n", "        .write_valid(regfile_write_valid),\n"
     "        .voor0(direct_write_valid || fifo_pop_entry.chip_select == 0 || (fifo_pop_entry.chip_select[1:0] & zsst1_reg_chip_mask(fifo_pop_entry.register_address)) != 0),\n"
     "        .voor1(!direct_write_valid && (fifo_pop_entry.chip_select == 0 || fifo_pop_entry.chip_select[2])),\n"),
    ("                             zsst1_reg_chip_mask(fifo_pop_entry.register_address)) != 0);\n",
     "                             (zsst1_reg_chip_mask(fifo_pop_entry.register_address) | {1'b0, zsst1_reg_chip_mask(fifo_pop_entry.register_address)[1] && !popped_command, 2'b00})) != 0);\n"),
    ("        texture_cmd.table_write = popped_texture_table;\n", "        texture_cmd.table_write = popped_texture_table;\n"
     "        texture_cmd.tmu = popped_texture_table ? {fifo_pop_entry.chip_select == 0 || fifo_pop_entry.chip_select[2], fifo_pop_entry.chip_select == 0 || fifo_pop_entry.chip_select[1]} :\n"
     "                          fifo_pop_entry.region[0] ? 2'b00 : {fifo_pop_entry.region_offset[21], !fifo_pop_entry.region_offset[21]};\n"),
], "sst1_device.sv": [
    ("    input  logic [23:0]                       texture_memory_size,\n", "    input  logic [23:0]                       texture_memory_size,\n    input  logic                              halve_tegel,    // fbiInit6 bit 30\n"),
    ("        .memory_base(fbi_memory_base),\n", "        .halve_tegel, .memory_base(fbi_memory_base),\n"),
    ("    sst1_tmu tmu (\n", "    voodoo2_tmus tmu (\n"),
], "fbi/sst1_fbi.sv": [
    ("    input  logic [39:0]                     memory_base,\n", "    input  logic                            halve_tegel,\n    input  logic [39:0]                     memory_base,\n"),
    ("        row_width = {20'd0, work.fbi_init1[7:4]} << 7;\n", "        row_width = {18'd0, work.fbi_init1[24], work.fbi_init1[7:4], halve_tegel} << 6;     // per 32 punten\n"),
    ("({16'd0, lfb.state.fbi_init1[7:4]} << 7)", "({14'd0, lfb.state.fbi_init1[24], lfb.state.fbi_init1[7:4], halve_tegel} << 6)", 5),
    ("        texture_sample.state = work;\n", "        texture_sample.s1 = tweede[0]; texture_sample.t1 = tweede[1]; texture_sample.w1 = tweede[2];\n        texture_sample.state = work;\n"),
    ("    logic stream_step, stream_issue, stream_dispatch, stream_pipeline_fire;\n", "    logic stream_step, stream_issue, stream_dispatch, stream_pipeline_fire;\n    logic signed [63:0] tweede [0:2];    // S, T en 1/W van de tweede textuureenheid voor dit punt\n    logic signed [17:0] tweede_dx, tweede_dy;\n"
     "    assign tweede_dx = (raster_x <<< 4) + 8 - ax;\n    assign tweede_dy = (raster_y <<< 4) + 8 - ay;\n"
     "    always_ff @(posedge clk) if (state == ST_TRI_STREAM ? stream_issue : state == ST_TRI_TEST)\n"
     "        for (int i = 0; i < 3; i++) tweede[i] <= $signed(work.stw1[i]) + (($signed(work.stw1[3 + i]) * tweede_dx + $signed(work.stw1[6 + i]) * tweede_dy) >>> 4);\n"),
]}
TWEE = bool(os.environ.get("VOODOO2"))
def lijst():
    """Alle bestanden met een wijziging, met hun (oud, nieuw, aantal)."""
    r = {k: list(v) for k, v in HERSTEL.items()}
    for extra in ([] if os.environ.get("ZONDER_SPRONG") else [HERSTEL_SPRONG]) + ([HERSTEL2] if TWEE else []):
        for k, v in extra.items(): r[k] = r.get(k, []) + v
    return r
def herstel(naam, tekst):
    """Geeft de tekst van een zSST-bestand terug, hersteld als het in HERSTEL staat (met TWEE ook in HERSTEL2)."""
    naam = os.path.basename(naam); paren = {os.path.basename(k): v for k, v in lijst().items()}.get(naam, [])
    for oud, nieuw, *n in paren:
        if tekst.count(oud) != (n or [1])[0]: raise SystemExit("zsst_herstel: %s ziet er anders uit dan verwacht; kijk of de fout daar al hersteld is" % naam)
        tekst = tekst.replace(oud, nieuw)
    return tekst
if __name__ == "__main__":
    z, uit = sys.argv[1:3]; os.makedirs(uit, exist_ok=True)
    for n in lijst():
        with open(f"{z}/{n}") as f: t = herstel(n, f.read())
        with open(f"{uit}/{os.path.basename(n)}", "w") as f: f.write(t)
