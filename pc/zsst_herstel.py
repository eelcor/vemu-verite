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
"""
import os, sys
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
]}
def herstel(naam, tekst):
    """Geeft de tekst van een zSST-bestand terug, hersteld als het in HERSTEL staat."""
    naam = os.path.basename(naam); paren = {os.path.basename(k): v for k, v in HERSTEL.items()}.get(naam, [])
    for oud, nieuw in paren:
        if tekst.count(oud) != 1: raise SystemExit("zsst_herstel: %s ziet er anders uit dan verwacht; kijk of de fout daar al hersteld is" % naam)
        tekst = tekst.replace(oud, nieuw)
    return tekst
if __name__ == "__main__":
    z, uit = sys.argv[1:3]; os.makedirs(uit, exist_ok=True)
    for n in HERSTEL:
        with open(f"{z}/{n}") as f: t = herstel(n, f.read())
        with open(f"{uit}/{os.path.basename(n)}", "w") as f: f.write(t)
