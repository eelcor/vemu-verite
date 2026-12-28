// Toetst de tabel van proef_zsst.py: beide adresblokken van zSST, zoals ze zijn en met de tabel, moeten altijd hetzelfde geven.
// De oude blokken heten hier *_oud. Alle 1024 standen van de lagen komen aan de beurt, met willekeurige andere ingangen.
module tb_zsst_tabel;
    import sst1_pkg::*;
    logic [22:0] ap; logic [31:0] wd; logic [3:0] we; sst1_render_state_t st;
    logic v1, v2; logic [22:0] o1, o2; logic [31:0] d1, d2; logic [3:0] e1, e2;
    logic signed [17:0] s, t; logic [3:0] lod; logic mag, cz, b1, b2; logic [3:0] x1, x2, y1, y2; logic [21:0] a1[4], a2[4];
    sst1_texture_layout_oud lo(.aperture_offset(ap), .write_data(wd), .write_enable(we), .state(st), .valid(v1), .memory_offset(o1), .memory_data(d1), .memory_enable(e1));
    sst1_texture_layout     ln(.aperture_offset(ap), .write_data(wd), .write_enable(we), .state(st), .valid(v2), .memory_offset(o2), .memory_data(d2), .memory_enable(e2));
    sst1_texture_address_oud ao(.tex_s(s), .tex_t(t), .lod_level(lod), .magnification(mag), .clamp_to_zero(cz), .state(st), .bilinear(b1), .ds(x1), .dt(y1), .address0(a1[0]), .address1(a1[1]), .address2(a1[2]), .address3(a1[3]));
    sst1_texture_address     an(.tex_s(s), .tex_t(t), .lod_level(lod), .magnification(mag), .clamp_to_zero(cz), .state(st), .bilinear(b2), .ds(x2), .dt(y2), .address0(a2[0]), .address1(a2[1]), .address2(a2[2]), .address3(a2[3]));
    int fout = 0, N = 200_000;
    initial begin
        st = '0; void'($value$plusargs("N=%d", N));
        for (int n = 0; n < N; n++) begin
            ap = 23'($urandom); wd = $urandom; we = 4'($urandom); s = 18'($urandom); t = 18'($urandom); mag = 1'($urandom); cz = ($urandom & 7) == 0;
            for (int i = 0; i < 9; i++) st.tmu_state[i] = $urandom;
            {st.tmu_state[1][22:18], lod, st.tmu_state[0][11]} = 10'(n); if ($urandom & 1) ap[20:17] = lod; if ($urandom & 1) ap[22:21] = 0;
            #1;
            if ({v1, o1, d1, e1} !== {v2, o2, d2, e2} || {b1, x1, y1, a1[0], a1[1], a1[2], a1[3]} !== {b2, x2, y2, a2[0], a2[1], a2[2], a2[3]}) begin
                fout++; if (fout < 5) $display("verschil bij %0d: %h %h, %h %h", n, o1, o2, a1[3], a2[3]); end
        end
        $display("tabel: %0d gevallen, %0d fout", N, fout); $finish;
    end
endmodule
