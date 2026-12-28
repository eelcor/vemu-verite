// risc_core.sv - RISC-kern van de Vérité V2x00: vijf trappen F, D, X1, X2, W [S] 2.12.
//
// - Sprongen worden in D beslist en hebben één vertragingsslot. Er wordt nooit iets ten onrechte uitgevoerd: wat D
//   verlaat, telt.
// - Wachttijden [S] 2.3/2.4: ALU 0, vermenigvuldigen en laden 1, seedsr 2. De kern wacht zelf (interlock).
// - Speciale registers (seg, flag, clip, seed ...) wachten hier ook zelf. Op de chip is dat een regel voor de
//   programmeur ("hazard"); code die zich daaraan houdt merkt geen verschil. [A]
// - Een vectorvermenigvuldiging start in één cyclus (de chip doet er twee over); het resultaat is even snel klaar.
// - Tekenopdrachten, step en spr gaan in volgorde uit W naar buiten via de eng_-poort. Een engine die de
//   schaduwregisters %128-%175 nodig heeft kijkt mee op de gw_-poort; bij dezelfde cyclus gaat gw_ vóór eng_.
// - eng_ready laag houdt nieuwe opdrachten en schrijven naar %128-%175 tegen in D; er kunnen er dan nog drie onderweg zijn.
`default_nettype none
module risc_core #(parameter [31:0] RESET_PC = 32'hFFFFFFF0) (
    input  wire         clk, rst,
    input  wire         run,                    // 0 = HoldRISC
    input  wire         stap,                   // puls: voer met run = 0 één instructie uit (StepRISC); stap_open tot hij D verlaat
    output reg          stap_open,
    input  wire         zet_v,                  // blijft staan tot zet_ok: vervang de instructie in D (StateData); alleen met run = 0
    input  wire  [31:0] zet_d,
    output wire         zet_ok,
    input  wire         flag_wacht,             // 1 = Flag lezen wacht tot de engines stil zijn; alleen voor vergelijken
    // instructies: aanvraag, daarna ack met de gegevens (volgende cyclus of later); één tegelijk
    output wire         imem_req,
    output wire  [31:0] imem_addr,
    input  wire         imem_ack,
    input  wire  [31:0] imem_data,
    // gegevens: 64 bits big-endian, be[7] = laagste adres; ook schrijfacties krijgen een ack
    output wire         icache_uit,             // Flag ICacheOff
    output wire         dmem_pre, dmem_ra,      // pre: vooruit ophalen, zonder ack; lvra: haal ook het volgende dubbelwoord op
    output wire         dmem_req,
    output wire         dmem_we,
    output wire  [31:0] dmem_addr,
    output wire  [7:0]  dmem_be,
    output wire  [63:0] dmem_wdata,
    input  wire         dmem_ack,
    input  wire  [63:0] dmem_rdata,
    // FIFO's
    input  wire  [31:0] fin_q0, fin_q1,
    input  wire  [5:0]  fin_cnt,
    output wire  [1:0]  fin_pop,
    input  wire  [3:0]  fout_cnt,
    output wire         fout_push,
    output wire  [31:0] fout_data,
    // registers meelezen en opdrachten voor de engines
    output wire         gw_even, gw_odd,
    output wire  [5:0]  gw_row,                 // register = {1, gw_row, oneven}
    output wire  [31:0] gw_deven, gw_dodd,
    output reg   [31:0] drawctl,
    output wire         eng_valid,
    output wire  [31:0] eng_insn,
    output wire  [2:0]  eng_beat,               // draw3-draw5: paar 0-4
    output wire  [31:0] eng_a0, eng_a1, eng_b0, eng_b1,
    input  wire         eng_ready, fill_idle, pe_idle,
    input  wire  [15:0] eng_cnt,                // Cnt van de Pixel Engine, geldig als pe_idle
    input  wire         eng_fifo_done,          // mbltfo/mbltf/cbltf heeft zijn woorden uit de FIFO gehaald
    // toestand
    input  wire  [31:0] flag_ext,               // bits van buiten: Comm (11:8), 17:16
    input  wire         clr_signal,             // host wist SignalSys
    output reg          halted,
    output reg   [23:0] halt_cause,
    output reg          illegal,                // puls: onbekende opcode, uitgevoerd als lege instructie
    output wire         d_issue,                // voor het testen: deze instructie verlaat D
    output wire  [31:0] d_pc, d_insn
);
    // ------------------------------------------------------------ toestand
    reg [15:0] seg;
    reg [31:0] flag, timer, riscintr;
    reg [7:0]  clip;
    reg [5:0]  scale;
    reg [31:0] seed;
    reg [12:0] seedidx;

    // pijplijn
    reg        x1_v, x2_v, w_v;
    reg [31:0] x1_ir, x2_ir, w_ir;
    reg [2:0]  x1_beat, x2_beat, w_beat;
    reg        w_uit;                                        // de opdracht in W is al uitgevoerd en wacht alleen nog
    reg        x1_we, x2_we, w_we;              // er is een doelregister
    reg        x1_vec, x2_vec, w_vec;           // het doel is een paar
    reg [7:0]  x1_d, x2_d, w_d;                 // doel na het oplossen van de vensters
    reg        x1_eng, x2_eng, w_eng;
    reg        x1_mul, x1_ld, x1_st, x1_sds, x1_seed, x1_clip, x1_sort0, x1_sort1, x1_unp;
    reg        x2_mul, x2_ld, x2_mem, x2_sds, x2_seed;
    reg        w_sds;
    reg [4:0]  x1_fn;
    reg [31:0] x1_a0, x1_a1, x1_b0, x1_b1, x1_off;
    reg [31:0] x2_a0, x2_a1, x2_b0, x2_b1, w_a0, w_a1, w_b0, w_b1;
    reg [31:0] x2_r0, x2_r1, w_r0, w_r1;
    reg [8:0]  x1_ptr;                          // sort: vensternummers van S3, S2, S1
    reg [2:0]  x2_adr;

    wire adv = !(x2_v && x2_mem && !dmem_ack);  // geheugen nog niet klaar: alles staat stil

    // ------------------------------------------------------------ F: npc is het adres dat nu wordt aangevraagd
    reg [31:0] pc_d, npc, ir_buf;
    reg        d_wacht, d_heeft;                // aanvraag loopt / instructie bewaard
    wire       d_valid = d_heeft || (d_wacht && imem_ack);
    wire [31:0] ir = d_heeft ? ir_buf : imem_data;
    wire       laatste;                         // laatste deelstap van deze instructie
    wire       d_gaat;                          // deelstap verlaat D
    wire       d_klaar = d_gaat && laatste;
    wire       is_halt;
    wire       neem;
    wire [31:0] doel;
    assign imem_req  = !rst && !halted && !(d_klaar && is_halt) && (d_klaar || (!d_heeft && !d_wacht));
    assign imem_addr = npc;
    wire [31:0] npc4 = {npc[31:24], npc[23:0] + 24'd4};      // blijft binnen 16 MB [S] 2.5

    always @(posedge clk) begin
        if (rst) begin
            npc <= RESET_PC; pc_d <= RESET_PC; d_wacht <= 0; d_heeft <= 0; ir_buf <= 0;
        end else begin
            if (d_wacht && imem_ack && !d_klaar) begin ir_buf <= imem_data; d_heeft <= 1; d_wacht <= 0; end
            if (d_klaar) begin d_heeft <= 0; d_wacht <= 0; end
            if (zet_ok) begin ir_buf <= zet_d; d_heeft <= 1; end                  // de pc verandert niet
            if (imem_req) begin d_wacht <= 1; pc_d <= npc; npc <= (d_klaar && neem) ? doel : npc4; end
        end
    end

    // ------------------------------------------------------------ D: ontleden
    wire [7:0] op = ir[31:24], fd = ir[23:16], fs2 = ir[15:8], fs1 = ir[7:0];
    reg  [2:0] beat;
    wire is_imm   = op < 8'h10;
    wire is_reg   = op[7:4] == 4'h1;
    wire is_vec   = op[7:5] == 3'b001;                       // 20-3F
    wire is_vs    = op[7:4] == 4'h3;
    wire is_alu   = op < 8'h40;
    wire is_imm2  = op >= 8'h40 && op <= 8'h4D;
    wire is_reg2  = op >= 8'h52 && op <= 8'h5E && op != 8'h5B;
    wire is_spr   = op == 8'h4E || op == 8'h4F || op == 8'h5F;
    wire is_bcc   = op >= 8'h60 && op <= 8'h65;
    wire is_jrel  = op == 8'h68 || op == 8'h6A;
    wire is_jabs  = op == 8'h6C || op == 8'h6E;
    wire is_jreg  = op == 8'h6F;
    wire is_getpc = op == 8'h6B;
    assign is_halt = op == 8'h6D;
    wire is_ld    = op == 8'h70 || op == 8'h71 || op == 8'h72 || op == 8'h74 || op == 8'h75;
    wire is_ldv   = op == 8'h74 || op == 8'h75;
    wire is_li    = op == 8'h76 || op == 8'h77;
    wire is_st    = op[7:3] == 5'b01111 && op != 8'h7B;      // 78-7F
    wire is_st2   = op == 8'h7E || op == 8'h7F;              // scr/scb: twee dubbelwoorden
    wire is_unp   = op >= 8'hC0 && op <= 8'hC3;
    wire is_sort  = op == 8'hC4;
    wire is_step  = op[7:4] == 4'hD;
    wire is_stepv = is_step && op[3];
    wire is_tri   = op == 8'hFE;
    wire is_dpar  = op == 8'hE0 || op == 8'hE1 || op == 8'hE4 || op == 8'hE5;
    wire is_fill  = op >= 8'hE7 && op <= 8'hEF;
    wire is_ffill = op == 8'hE7 || op == 8'hEB || op == 8'hEF;       // haalt zelf woorden uit de FIFO
    wire is_dprm  = (op >= 8'hF0 && op <= 8'hF3) || (op >= 8'hF8 && op <= 8'hFD);
    wire is_eng   = is_spr || is_step || is_tri || is_dpar || is_fill || is_dprm;
    wire is_pre   = op == 8'h73;
    wire k_mul    = op[3:0] >= 4'h8 && op[3:0] <= 4'hD;
    wire is_clip  = is_alu && op[3:0] == 4'hE;
    wire is_mul   = is_alu && k_mul;
    wire is_sds   = op == 8'h42 || op == 8'h53;
    wire is_seed  = is_sds || op == 8'hD1 || op == 8'hD9;
    wire bekend   = is_alu || is_imm2 || is_reg2 || is_spr || is_bcc || is_jrel || is_jabs || is_jreg || is_getpc || is_halt
                 || is_ld || is_li || is_pre || is_st || is_unp || is_sort || is_eng;

    // deelstappen
    wire [2:0] paren = !op[3] ? (op[1] ? 3'd2 : 3'd1) : (3'd3 + {1'b0, op[2:1]});    // draw1-draw5
    wire [2:0] aantal = is_dprm ? paren : (is_sort || is_st2) ? 3'd2 : 3'd1;
    assign laatste = beat + 3'd1 == aantal;
    wire [7:0] dbeat = is_dprm ? {4'b0, beat, 1'b0} : 8'd0;

    // bronnen: a = veld S2, b = veld S1
    wire use_a = is_alu || is_imm2 || (is_reg2 && op != 8'h52) || op == 8'h4F || op == 8'h5F || is_st
              || (is_sort && beat == 0) || (is_eng && !is_spr);
    wire use_b = is_reg || is_vec || is_reg2 || op == 8'h5F || is_bcc || is_jreg || is_ld || is_pre || is_st
              || is_unp || is_sort || (is_eng && !is_spr);
    wire vec_b = (is_vec && !is_vs) || is_stepv || is_tri || is_dpar || is_dprm;
    wire vec_a = is_vec || is_stepv || is_tri || is_dpar || is_dprm || is_fill || op == 8'h7C;

    function [7:0] venster(input [7:0] i, input [15:0] sg);  // %64-%127 via Seg [S] 3.3
        reg [2:0] p;
        begin
            case (i[5:4])
                2'd0: p = sg[2:0];
                2'd1: p = sg[6:4];
                2'd2: p = sg[10:8];
                default: p = sg[14:12];
            endcase
            venster = (i[7:6] == 2'b01) ? {1'b1, p, i[3:0]} : i;
        end
    endfunction
    wire [7:0] veld_a = fs2 + dbeat;
    wire [7:0] veld_b = (is_sort && beat == 1) ? fd : fs1 + dbeat;
    wire [7:0] veld_d = fd + dbeat;
    wire [7:0] ia = venster(veld_a, seg);
    wire [7:0] ib = venster(veld_b, seg);
    wire [7:0] id = venster(veld_d, seg);
    wire [7:0] is1 = venster(fs1, seg);                      // sort: S1 ook in deelstap 1

    // doelregister
    wire cnt_schrijft = op == 8'hE0 || (is_dprm && !op[0]);          // schrijft alleen terug als er getekend wordt
    // De kern houdt Cnt zelf bij, zodat een losse draw niet op de Pixel Engine hoeft te wachten. Na drawp weet hij hem niet
    // (cnt_ok laag); dan wacht de volgende draw tot de engine stil is en geldt eng_cnt.
    reg  [15:0] cnt_k;
    reg         cnt_ok;
    wire [15:0] cnt_nu = cnt_ok ? cnt_k : eng_cnt;
    // Losse draws (draw1-draw5, elk één pixel) die nog onderweg zijn, gaan er al vast af; dan hoeft de volgende draw daar niet op te wachten.
    // De specificatie rekent 3 cycli per losse draw [S] 2.9.
    function losse_draw(input [7:0] o); losse_draw = !o[0] && (o[7:2] == 6'b111100 || o[7:2] == 6'b111110 || o == 8'hFC); endfunction
    function zet_cnt(input [7:0] o);                         // verandert Cnt op een andere manier: step cnt, stepv cnt, drawp, rdrawp, rdraw
        zet_cnt = o == 8'hD7 || o == 8'hDF || o == 8'hE0 || o == 8'hE1 || (o[0] && (o[7:2] == 6'b111100 || o[7:2] == 6'b111110 || o == 8'hFD));
    endfunction
    wire [1:0] cnt_af = {1'b0, x1_v && x1_eng && x1_beat == 0 && losse_draw(x1_ir[31:24])} + {1'b0, x2_v && x2_eng && x2_beat == 0 && losse_draw(x2_ir[31:24])}
                      + {1'b0, w_v && !w_uit && w_eng && w_beat == 0 && losse_draw(w_ir[31:24])};
    wire cnt_goed = (op == 8'hE0) ? cnt_nu != 0 : (!cnt_nu[15] && (cnt_ok ? cnt_nu[14:2] != 0 || cnt_nu[1:0] > cnt_af : cnt_nu != 0));
    reg  cnt_goed_q;
    wire heeft_d = (is_alu && !is_clip) || is_imm2 || is_reg2 || is_jreg || is_getpc || is_ld || is_li || is_unp
                || is_step || is_tri || is_fill || op == 8'hE4 || op == 8'hE5
                || (cnt_schrijft && (beat == 0 ? cnt_goed : cnt_goed_q));
    wire kan_d   = heeft_d || cnt_schrijft;
    wire vec_d   = is_vec || is_ldv || is_unp || is_stepv || is_tri || is_dpar || is_dprm;
    wire is_link = op == 8'h6A || op == 8'h6E;               // rjmpl en jmpl schrijven ra = %254
    wire sort_schrijft = is_sort && beat == 1;               // sort schrijft Seg = %35
    wire        d_we  = heeft_d || is_link || sort_schrijft;
    wire [7:0]  d_dst = is_link ? 8'd254 : sort_schrijft ? 8'd35 : id;

    // ------------------------------------------------------------ D: waarden
    function [31:0] konst(input [4:0] i);                    // [S] tabel 2.2a
        case (i)
            5'd2:  konst = 32'h00008000;  5'd3:  konst = 32'h80000000;  5'd4:  konst = 32'hFF000000;
            5'd5:  konst = 32'h00FF0000;  5'd6:  konst = 32'h0000FF00;  5'd7:  konst = 32'h000000FF;
            5'd8:  konst = 32'hFFFF0000;  5'd9:  konst = 32'h0000FFFF;  5'd10: konst = 32'hFF00FF00;
            5'd11: konst = 32'h00FF00FF;  5'd13: konst = 32'hFFFFFFFF;  5'd15: konst = 32'h00010000;
            5'd16: konst = 32'hFFFFFFFF;  5'd17: konst = 32'h00010000;  5'd18: konst = 32'h007FFFFF;
            5'd19: konst = 32'h02000000;  5'd20: konst = 32'h00800000;  5'd21: konst = 32'h00020000;
            5'd22, 5'd23, 5'd24, 5'd25, 5'd26, 5'd27, 5'd28, 5'd29, 5'd30, 5'd31:
                   konst = {16'b0, 5'b10110 + (i - 5'd22), 11'b0};
            default: konst = 32'b0;
        endcase
    endfunction
    function [31:0] draai(input [31:0] x); draai = {x[7:0], x[15:8], x[23:16], x[31:24]}; endfunction

    // %32 en %33; scr/scb gebruiken hetzelfde woord in beide deelstappen en halen het pas in de laatste weg
    wire a_pop = use_a && (beat == 0 || is_st2) && ia[7:1] == 7'd16;
    wire b_pop = use_b && (beat == 0 || is_st2) && ib[7:1] == 7'd16;
    wire a_kijk = use_a && ia[7:1] == 7'd20;                 // %40 en %41
    wire b_kijk = use_b && ib[7:1] == 7'd20;
    // twee woorden in één instructie: S2 eerst, maar bij opslaan eerst het basisregister S1
    wire [31:0] fa = (a_pop && b_pop && is_st)  ? fin_q1 : fin_q0;
    wire [31:0] fb = (a_pop && b_pop && !is_st) ? fin_q1 : fin_q0;
    wire [1:0]  pops = {1'b0, a_pop} + {1'b0, b_pop};

    wire x1_s = x1_v && x1_we, x2_s = x2_v && x2_we, w_s = w_v && w_we;
    wire [4:0] fout_straks = {1'b0, fout_cnt} + {4'b0, x1_s && x1_d == 8'd33} + {4'b0, x2_s && x2_d == 8'd33} + {4'b0, w_s && w_d == 8'd33};
    wire eng_onderweg = (x1_v && x1_eng) || (x2_v && x2_eng) || (w_v && w_eng);
    // vullingen en draws wachten op elkaar [S] 2.9, 2.10, 2.11
    function vul(input [7:0] o); vul = o >= 8'hE7 && o <= 8'hEF; endfunction
    wire vul_onderweg = (x1_v && vul(x1_ir[31:24])) || (x2_v && vul(x2_ir[31:24])) || (w_v && vul(w_ir[31:24]));
    wire pe_onderweg  = (x1_v && x1_eng && !vul(x1_ir[31:24])) || (x2_v && x2_eng && !vul(x2_ir[31:24])) || (w_v && w_eng && !vul(w_ir[31:24]));
    wire s_beurt = (is_fill && (!pe_idle || pe_onderweg)) || ((is_dpar || is_dprm || is_tri) && (!fill_idle || vul_onderweg));
    wire eng_druk = !fill_idle || !pe_idle || eng_onderweg;               // PixelBusy [S] tabel 3.2
    wire [31:0] flag_r = {fin_cnt != 0, 31'b0} | (flag & 32'h7FFFFFFF) | (flag_ext & 32'h00030F00) | {30'b0, eng_druk, 1'b0}
                       | {29'b0, fout_straks < 5'd6, 2'b0};         // FIFOOutRdy telt ook wat nog onderweg is
    wire [31:0] rint_r = {|(riscintr[5:0] & riscintr[21:16]), 31'b0} | riscintr;

    function [31:0] speciaal(input [4:0] i, input [31:0] f, input [31:0] s_seed, input [31:0] s_seg, input [31:0] s_scale,
                             input [31:0] s_flag, input [31:0] s_clip, input [31:0] s_timer, input [31:0] s_rint);
        case (i)
            5'd0, 5'd8:  speciaal = draai(f);                // swfifo, npswfifo
            5'd1, 5'd9:  speciaal = f;                       // fifo, npfifo
            5'd2:  speciaal = s_seed;
            5'd3:  speciaal = s_seg;
            5'd4:  speciaal = s_scale;
            5'd5:  speciaal = s_flag;
            5'd6:  speciaal = s_clip;
            5'd7:  speciaal = s_timer;
            5'd14: speciaal = s_clip & 32'h3C;               // winclip
            5'd15: speciaal = s_rint;
            5'd24: speciaal = 32'hFFFFF000;
            5'd25: speciaal = 32'hFFFFF800;
            default: speciaal = 32'b0;
        endcase
    endfunction
    wire [31:0] seg_r = {seedidx, 3'b0, seg | 16'h8888};
    wire [31:0] sa_e = speciaal({ia[4:1], 1'b0}, fa, seed, seg_r, {26'b0, scale}, flag_r, {24'b0, clip}, timer, rint_r);
    wire [31:0] sa_o = speciaal({ia[4:1], 1'b1}, fa, seed, seg_r, {26'b0, scale}, flag_r, {24'b0, clip}, timer, rint_r);
    wire [31:0] sb_e = speciaal({ib[4:1], 1'b0}, fb, seed, seg_r, {26'b0, scale}, flag_r, {24'b0, clip}, timer, rint_r);
    wire [31:0] sb_o = speciaal({ib[4:1], 1'b1}, fb, seed, seg_r, {26'b0, scale}, flag_r, {24'b0, clip}, timer, rint_r);

    // registerbestand met bypass uit X1, X2 en W
    wire [31:0] x1_r0, x1_r1, x2_u0, x2_u1, w_u0, w_u1;
    wire        x1_nog = x1_mul || x1_ld || x1_sds;          // resultaat nog niet klaar
    wire        x2_nog = x2_sds;
    wire x1_g = x1_v && x1_we && x1_d[7], x2_g = x2_v && x2_we && x2_d[7], w_g = w_v && w_we && w_d[7];
    wire x1_ge = x1_g && (x1_vec || !x1_d[0]), x1_go = x1_g && (x1_vec || x1_d[0]);
    wire x2_ge = x2_g && (x2_vec || !x2_d[0]), x2_go = x2_g && (x2_vec || x2_d[0]);
    wire w_ge  = w_g  && (w_vec  || !w_d[0]),  w_go  = w_g  && (w_vec  || w_d[0]);
    wire [31:0] x1_qo = x1_vec ? x1_r1 : x1_r0, x2_qo = x2_vec ? x2_u1 : x2_u0, w_qo = w_vec ? w_u1 : w_u0;

    wire [31:0] ga_e, ga_o, gb_e, gb_o;
    vrt_regs u_regs (.clk(clk), .ra(ia[6:1]), .rb(ib[6:1]), .a_e(ga_e), .a_o(ga_o), .b_e(gb_e), .b_o(gb_o),
                     .we_e(w_ge && adv), .we_o(w_go && adv), .wa(w_d[6:1]), .wd_e(w_u0), .wd_o(w_qo));

    wire a1 = x1_d[6:1] == ia[6:1], a2 = x2_d[6:1] == ia[6:1], a3 = w_d[6:1] == ia[6:1];
    wire b1 = x1_d[6:1] == ib[6:1], b2 = x2_d[6:1] == ib[6:1], b3 = w_d[6:1] == ib[6:1];
    wire [31:0] ha_e = (x1_ge && a1) ? x1_r0 : (x2_ge && a2) ? x2_u0 : (w_ge && a3) ? w_u0 : ga_e;
    wire [31:0] ha_o = (x1_go && a1) ? x1_qo : (x2_go && a2) ? x2_qo : (w_go && a3) ? w_qo : ga_o;
    wire [31:0] hb_e = (x1_ge && b1) ? x1_r0 : (x2_ge && b2) ? x2_u0 : (w_ge && b3) ? w_u0 : gb_e;
    wire [31:0] hb_o = (x1_go && b1) ? x1_qo : (x2_go && b2) ? x2_qo : (w_go && b3) ? w_qo : gb_o;

    wire [31:0] va_e = ia[7] ? ha_e : ia[5] ? sa_e : konst({ia[4:1], 1'b0});
    wire [31:0] va_o = ia[7] ? ha_o : ia[5] ? sa_o : konst({ia[4:1], 1'b1});
    wire [31:0] vb_e = ib[7] ? hb_e : ib[5] ? sb_e : konst({ib[4:1], 1'b0});
    wire [31:0] vb_o = ib[7] ? hb_o : ib[5] ? sb_o : konst({ib[4:1], 1'b1});
    wire [31:0] a0 = (vec_a || !ia[0]) ? va_e : va_o;
    wire [31:0] b0 = (vec_b || !ib[0]) ? vb_e : vb_o;

    // ------------------------------------------------------------ D: wachten
    // een helft telt alleen mee als die ook gelezen wordt
    wire ra_e = use_a && ia[7] && (vec_a || !ia[0]), ra_o = use_a && ia[7] && (vec_a || ia[0]);
    wire rb_e = use_b && ib[7] && (vec_b || !ib[0]), rb_o = use_b && ib[7] && (vec_b || ib[0]);
    // de jongste schrijver geldt: staat er een klaar resultaat in X1, dan doet X2 er niet toe
    wire w1 = x1_nog && ((ra_e && x1_ge && a1) || (ra_o && x1_go && a1) || (rb_e && x1_ge && b1) || (rb_o && x1_go && b1));
    wire w2 = x2_nog && ((ra_e && x2_ge && a2 && !(x1_ge && a1)) || (ra_o && x2_go && a2 && !(x1_go && a1))
                      || (rb_e && x2_ge && b2 && !(x1_ge && b1)) || (rb_o && x2_go && b2 && !(x1_go && b1)));

    function leest(input [7:0] n, input ua, input [7:0] i, input pa, input ub, input [7:0] j, input pb);
        leest = (ua && (i == n || (pa && i[7:1] == n[7:1]))) || (ub && (j == n || (pb && j[7:1] == n[7:1])));
    endfunction
    function onderweg(input [7:0] n, input v1, input [7:0] d1, input v2, input [7:0] d2, input v3, input [7:0] d3);
        onderweg = (v1 && d1 == n) || (v2 && d2 == n) || (v3 && d3 == n);
    endfunction
    wire via_seg = (use_a && veld_a[7:6] == 2'b01) || (use_b && veld_b[7:6] == 2'b01) || (kan_d && fd[7:6] == 2'b01);
    wire lees_seg = via_seg || is_sort || leest(8'd35, use_a, ia, vec_a, use_b, ib, vec_b);
    wire lees_flag = leest(8'd37, use_a, ia, vec_a, use_b, ib, vec_b);
    wire naar_fout = heeft_d && id == 8'd33;
    wire s_seg   = lees_seg && onderweg(8'd35, x1_s, x1_d, x2_s, x2_d, w_s, w_d);
    wire s_flag  = (naar_fout || lees_flag) && onderweg(8'd37, x1_s, x1_d, x2_s, x2_d, w_s, w_d);
    wire s_druk  = flag_wacht && lees_flag && eng_druk;
    wire s_timer = leest(8'd39, use_a, ia, vec_a, use_b, ib, vec_b) && onderweg(8'd39, x1_s, x1_d, x2_s, x2_d, w_s, w_d);
    wire s_rint  = leest(8'd47, use_a, ia, vec_a, use_b, ib, vec_b) && onderweg(8'd47, x1_s, x1_d, x2_s, x2_d, w_s, w_d);
    wire s_seed  = (x1_v && x1_seed && (leest(8'd34, use_a, ia, vec_a, use_b, ib, vec_b) || leest(8'd36, use_a, ia, vec_a, use_b, ib, vec_b)
                                        || leest(8'd35, use_a, ia, vec_a, use_b, ib, vec_b)))
                || (x2_v && x2_seed && leest(8'd34, use_a, ia, vec_a, use_b, ib, vec_b));
    wire s_clip  = x1_v && (x1_clip || x1_sort1)
                && (leest(8'd38, use_a, ia, vec_a, use_b, ib, vec_b) || leest(8'd46, use_a, ia, vec_a, use_b, ib, vec_b));

    reg  ffill_bezig;                                        // de Fill Engine bezit de invoer-FIFO
    wire raakt_fin = a_pop || b_pop || a_kijk || b_kijk;
    wire s_fin   = (raakt_fin || is_ffill || lees_flag) && ffill_bezig;
    wire s_leeg  = fin_cnt < {4'b0, pops} || ((a_kijk || b_kijk) && fin_cnt == 0);
    wire s_vol   = naar_fout && fout_straks >= (flag[30] ? 5'd8 : 5'd6);          // [S] 3.1, tabel 3.2
    wire s_eng   = !eng_ready && (is_eng || (heeft_d && id[7] && id[6:0] < 7'd48));
    // met drawctl[3:0] = 11 tekent een draw niets en blijft Cnt staan; dan, en als drawctl nog verandert, geldt cnt_af niet
    wire cnt_vast = op != 8'hE0 && drawctl[3:0] != 4'd11 && !onderweg(8'd40, x1_s, x1_d, x2_s, x2_d, w_s, w_d)
                 && !(x1_v && x1_eng && zet_cnt(x1_ir[31:24])) && !(x2_v && x2_eng && zet_cnt(x2_ir[31:24])) && !(w_v && w_eng && zet_cnt(w_ir[31:24]));
    wire s_cnt   = cnt_schrijft && beat == 0 && (cnt_ok ? eng_onderweg && !cnt_vast : eng_druk);
    wire wacht = w1 || w2 || s_seg || s_flag || s_druk || s_timer || s_rint || s_seed || s_clip || s_fin || s_leeg || s_vol || s_eng || s_cnt || s_beurt;

    // Vasthouden gebeurt tussen twee instructies: een begonnen instructie met deelstappen maakt hij af.
    assign d_gaat  = d_valid && !wacht && adv && (run || stap_open || beat != 0) && !halted && !rst;
    assign zet_ok  = zet_v && !run && !stap_open && beat == 0 && !rst && (d_heeft || halted);
    assign fin_pop = (d_gaat && (laatste || !is_st2)) ? pops : 2'd0;
    assign d_issue = d_klaar;
    assign d_pc = pc_d;
    assign d_insn = ir;

    // ------------------------------------------------------------ D: sprongen (npc = adres van het vertragingsslot)
    reg waar;
    always @* case (op[2:0])
        3'd0: waar = b0 == 0;
        3'd1: waar = b0 != 0;
        3'd2: waar = !b0[31];
        3'd3: waar = b0[31];
        3'd4: waar = !b0[31] && b0 != 0;
        default: waar = b0[31] || b0 == 0;
    endcase
    assign neem = is_jrel || is_jabs || is_jreg || (is_bcc && waar);
    wire [31:0] sprong = is_bcc ? {{14{ir[23]}}, ir[23:8], 2'b0} : {{6{ir[23]}}, ir[23:0], 2'b0};
    assign doel = is_jreg ? b0 : is_jabs ? {{6{ir[23]}}, ir[23:0], 2'b0} : npc + sprong;

    // bewerking en operanden voor X1
    reg [4:0] fn;
    always @* begin
        fn = 5'd0;                                           // optellen: adres, step, tri, doorgeven
        if (is_alu) fn = {1'b0, op[3:0]};
        else case (op)
            8'h41: fn = 5'd1;
            8'h43: fn = 5'd3;
            8'h44, 8'h54: fn = 5'd16;
            8'h45, 8'h55: fn = 5'd17;
            8'h46, 8'h56: fn = 5'd18;
            8'h47, 8'h57: fn = 5'd19;
            8'h48, 8'h58: fn = 5'd20;
            8'h49, 8'h59: fn = 5'd21;
            8'h4A, 8'h5A: fn = 5'd22;
            8'h4C, 8'h5C: fn = 5'd23;
            8'h4D, 8'h5D: fn = 5'd24;
            8'h52: fn = 5'd25;
            8'h5E: fn = 5'd26;
            default: fn = 5'd0;
        endcase
    end
    reg [31:0] na0, nb0;
    always @* begin
        na0 = a0;
        nb0 = b0;
        if (is_imm || is_imm2) nb0 = {24'b0, fs1};
        case (op)
            8'h40, 8'h41, 8'h43: nb0 = {8'b0, fs1, 16'b0};   // addif, subif, subfif
            8'h4B: nb0 = {16'b0, fs1, 8'b0};                 // addsl8
            8'h4E: begin na0 = {16'b0, ir[23:8]}; nb0 = {24'b0, fs1}; end
            8'h4F: nb0 = {24'b0, fs1};
            8'h76: begin na0 = {16'b0, ir[15:0]}; nb0 = 0; end
            8'h77: begin na0 = {ir[15:0], 16'b0}; nb0 = 0; end
            8'h6B: begin na0 = pc_d; nb0 = 32'd8; end        // getpc
            8'h6A, 8'h6E, 8'h6F: begin na0 = npc; nb0 = 32'd4; end
            default: ;
        endcase
    end
    reg [31:0] off;
    always @* case (op)
        8'h70: off = {24'b0, fs2};
        8'h71: off = {23'b0, fs2, 1'b0};
        8'h72: off = {22'b0, fs2, 2'b0};
        8'h73, 8'h74, 8'h75: off = {21'b0, fs2, 3'b0};
        8'h78: off = {24'b0, fd};
        8'h79: off = {23'b0, fd, 1'b0};
        8'h7A: off = {22'b0, fd, 2'b0};
        default: off = {21'b0, fd, 3'b0} + {28'b0, beat[0], 3'b0};
    endcase

    always @(posedge clk) begin
        if (rst) begin
            stap_open <= 0; x1_v <= 0; beat <= 0; halted <= 0; halt_cause <= 0; illegal <= 0; cnt_goed_q <= 0; ffill_bezig <= 0;
        end else begin
            illegal <= d_klaar && !bekend;
            if (d_gaat) begin
                beat <= laatste ? 3'd0 : beat + 3'd1;
                if (beat == 0) cnt_goed_q <= cnt_goed;
                if (is_halt) begin halted <= 1; halt_cause <= ir[23:0]; end
            end
            if (stap && !run) stap_open <= 1; else if (d_klaar) stap_open <= 0;
            if (zet_ok) halted <= 0;                         // een gestopte kern gaat zo verder [A]
            if (d_gaat && is_ffill) ffill_bezig <= 1;
            else if (eng_fifo_done) ffill_bezig <= 0;
            if (adv) x1_v <= d_gaat;
        end
        if (adv) begin
            x1_ir <= ir; x1_beat <= beat; x1_we <= d_we; x1_vec <= vec_d; x1_d <= d_dst; x1_eng <= is_eng;
            x1_mul <= is_mul; x1_ld <= is_ld; x1_st <= is_st; x1_sds <= is_sds; x1_seed <= is_seed; x1_clip <= is_clip;
            x1_sort0 <= is_sort && beat == 0; x1_sort1 <= sort_schrijft; x1_unp <= is_unp;
            x1_fn <= fn; x1_a0 <= na0; x1_b0 <= nb0; x1_off <= off;
            x1_a1 <= vec_a ? va_o : 32'b0;
            x1_b1 <= is_vs ? b0 : vec_b ? vb_o : 32'b0;
            x1_ptr <= {id[6:4], ia[6:4], is1[6:4]};
        end
    end

    // ------------------------------------------------------------ X1
    wire [31:0] alu0, alu1;
    wire        gr0, gr1;
    vrt_alu u_alu0 (.fn(x1_fn), .a(x1_a0), .b(x1_b0), .r(alu0), .groter(gr0));
    vrt_alu u_alu1 (.fn(x1_fn), .a(x1_a1), .b(x1_b1), .r(alu1), .groter(gr1));

    // uitpakken [S] 2.3b
    reg [31:0] unp0, unp1;
    always @* case (x1_ir[25:24])
        2'd0: begin unp0 = {x1_b0[31:16], 16'b0}; unp1 = {x1_b0[15:0], 16'b0}; end
        2'd1: begin unp0 = {x1_b0[15:0], 16'b0};  unp1 = {x1_b0[31:16], 16'b0}; end
        2'd2: begin unp0 = {8'b0, x1_b0[23:16], 16'b0}; unp1 = {8'b0, x1_b0[31:24], 16'b0}; end
        default: begin unp0 = {8'b0, x1_b0[15:8], 16'b0}; unp1 = {8'b0, x1_b0[7:0], 16'b0}; end
    endcase

    // sort: deelstap 0 bewaart S2 en S1, deelstap 1 levert S3. Bij gelijke waarden komt S1 eerst, dan S2 [S]
    reg signed [31:0] so2, so1;
    wire signed [31:0] so3 = x1_b0;
    wire g12 = so1 > so2, g13 = so1 > so3, g23 = so2 > so3;
    wire [1:0] kl = (!g12 && !g13) ? 2'd1 : (g12 && !g23) ? 2'd2 : 2'd3;
    wire [1:0] gt = (!g13 && !g23) ? 2'd3 : (!g12 && g23) ? 2'd2 : 2'd1;
    wire [1:0] md = 2'd0 - kl - gt;                          // 1 + 2 + 3 = 6 = 2 modulo 4
    wire [1:0] mdn = md + 2'd2;
    function [2:0] wijzer(input [1:0] n, input [8:0] p);
        wijzer = (n == 2'd1) ? p[2:0] : (n == 2'd2) ? p[5:3] : p[8:6];
    endfunction
    wire signed [31:0] vmax = (gt == 2'd1) ? so1 : (gt == 2'd2) ? so2 : so3;
    wire signed [31:0] vmin = (kl == 2'd1) ? so1 : (kl == 2'd2) ? so2 : so3;
    wire signed [33:0] cmax = ($signed({{2{vmax[31]}}, vmax}) + 34'sd65535) >>> 16;
    wire signed [33:0] cmin = ($signed({{2{vmin[31]}}, vmin}) + 34'sd65535) >>> 16;
    wire        leeg_drie = (cmax - 34'sd1) < cmin;          // de driehoek raakt geen beeldregel
    wire [31:0] sort_seg = {17'b0, seg[14:12], 1'b0, wijzer(gt, x1_ptr), 1'b0, wijzer(mdn, x1_ptr), 1'b0, wijzer(kl, x1_ptr)};

    assign x1_r0 = x1_unp ? unp0 : x1_sort1 ? sort_seg : alu0;
    assign x1_r1 = x1_unp ? unp1 : alu1;

    // seed: plaats van het hoogste 1-bit, en de 13 bits erna als index [S] 3.5
    reg [5:0] msb;
    integer j;
    always @* begin
        msb = 6'd0;
        for (j = 0; j < 32; j = j + 1) if (x1_a0[j]) msb = j[5:0] + 6'd1;
    end
    wire [5:0]  naar_links = 6'd32 - msb;
    wire [31:0] genorm = x1_a0 << naar_links[4:0];
    wire [12:0] idx13 = (msb == 0) ? 13'd0 : genorm[30:18];
    wire [15:0] rom_q;
    vrt_seedrom u_rom (.clk(clk), .en(adv), .a(idx13), .q(rom_q));

    // geheugen
    assign dmem_addr = x1_b0 + x1_off;
    assign dmem_req  = x1_v && (x1_ld || x1_st) && adv && !rst;
    assign dmem_we   = x1_st;
    assign dmem_pre  = x1_v && x1_ir[31:24] == 8'h73 && adv && !rst;
    assign dmem_ra   = x1_ir[31:24] == 8'h75;
    assign icache_uit = flag[3];
    reg [7:0]  be;
    reg [63:0] wd;
    wire [2:0] ba = dmem_addr[2:0];
    wire [15:0] helft = x1_beat[0] ? x1_a0[15:0] : x1_a0[31:16];     // scr/scb: twee bytes per dubbelwoord
    always @* case (x1_ir[31:24])
        8'h70, 8'h78: begin be = 8'h80 >> ba; wd = {8{x1_a0[7:0]}}; end
        8'h71, 8'h79: begin be = 8'hC0 >> {ba[2:1], 1'b0}; wd = {4{x1_a0[15:0]}}; end
        8'h72, 8'h7A: begin be = ba[2] ? 8'h0F : 8'hF0; wd = {2{x1_a0}}; end
        8'h7D: begin be = 8'hAA; wd = {x1_a0[31:24], 8'b0, x1_a0[23:16], 8'b0, x1_a0[15:8], 8'b0, x1_a0[7:0], 8'b0}; end
        8'h7E: begin be = 8'h44; wd = {8'b0, helft[15:8], 16'b0, 8'b0, helft[7:0], 16'b0}; end
        8'h7F: begin be = 8'h11; wd = {24'b0, helft[15:8], 24'b0, helft[7:0]}; end
        default: begin be = 8'hFF; wd = {x1_a0, x1_a1}; end
    endcase
    assign dmem_be = be;
    assign dmem_wdata = wd;

    reg signed [63:0] x2_p0, x2_p1;
    reg x2_nul;
    always @(posedge clk) begin
        if (rst) x2_v <= 0;
        else if (adv) x2_v <= x1_v;
        if (adv) begin
            x2_ir <= x1_ir; x2_beat <= x1_beat; x2_we <= x1_we; x2_vec <= x1_vec; x2_d <= x1_d; x2_eng <= x1_eng;
            x2_mul <= x1_mul; x2_ld <= x1_ld; x2_mem <= x1_ld || x1_st; x2_sds <= x1_sds; x2_seed <= x1_seed;
            x2_a0 <= x1_a0; x2_a1 <= x1_a1; x2_b0 <= x1_b0; x2_b1 <= x1_b1; x2_r0 <= x1_r0; x2_r1 <= x1_r1;
            x2_p0 <= $signed(x1_a0) * $signed(x1_b0);
            x2_p1 <= $signed(x1_a1) * $signed(x1_b1);
            x2_adr <= dmem_addr[2:0];
            x2_nul <= msb == 0;
            if (x1_v && x1_sort0) begin so2 <= x1_a0; so1 <= x1_b0; end
        end
        if (rst) begin clip <= 0; scale <= 0; seedidx <= 0; end
        else if (adv && x1_v) begin
            if (x1_clip) clip <= x1_ir[29] ? {clip[5:2], gr0, gr1, 2'b0} : {clip[6:2], gr0, 2'b0};   // [S] 2.3a
            if (x1_sort1) clip <= {clip[3:2], {4{leeg_drie}}, 2'b0};
            if (x1_seed) begin scale <= msb; seedidx <= idx13; end
        end
    end

    // ------------------------------------------------------------ X2
    function [31:0] schuif(input [3:0] k, input [63:0] p);   // [S] tabel 2.3a
        case (k)
            4'h8: schuif = p[31:0];
            4'h9: schuif = p[39:8];
            4'hA: schuif = p[47:16];
            4'hB: schuif = p[55:24];
            4'hC: schuif = p[63:32];
            default: schuif = p[62:31];
        endcase
    endfunction
    wire [31:0] woord = x2_adr[2] ? dmem_rdata[31:0] : dmem_rdata[63:32];
    wire [15:0] half  = x2_adr[1] ? woord[15:0] : woord[31:16];
    wire [31:0] geladen = (x2_ir[31:24] == 8'h70) ? {24'b0, x2_adr[0] ? half[7:0] : half[15:8]}
                        : (x2_ir[31:24] == 8'h71) ? {16'b0, half}
                        : (x2_ir[31:24] == 8'h72) ? woord : dmem_rdata[63:32];
    assign x2_u0 = x2_mul ? schuif(x2_ir[27:24], x2_p0) : x2_ld ? geladen : x2_r0;
    assign x2_u1 = x2_mul ? schuif(x2_ir[27:24], x2_p1) : x2_ld ? dmem_rdata[31:0] : x2_r1;

    reg        w_nul;
    reg [15:0] w_rom;
    reg [6:0]  w_sch;                                        // scale - S1
    reg [5:0]  x2_scale;
    always @(posedge clk) begin
        if (adv) x2_scale <= msb;
        if (rst) begin w_v <= 0; seed <= 0; end
        else if (adv) begin
            w_v <= x2_v;
            if (x2_v && x2_seed) seed <= x2_nul ? 32'h7FFFFFFF : {rom_q, 16'b0};
        end
        if (adv) begin
            w_ir <= x2_ir; w_beat <= x2_beat; w_we <= x2_we; w_vec <= x2_vec; w_d <= x2_d; w_eng <= x2_eng; w_sds <= x2_sds;
            w_a0 <= x2_a0; w_a1 <= x2_a1; w_b0 <= x2_b0; w_b1 <= x2_b1; w_r0 <= x2_u0; w_r1 <= x2_u1;
            w_nul <= x2_nul; w_rom <= rom_q; w_sch <= {1'b0, x2_scale} - {2'b0, x2_b0[4:0]};
        end
    end

    // ------------------------------------------------------------ W
    wire [6:0]  w_neg = -w_sch;
    wire [31:0] w_seed = {w_rom, 16'b0};
    wire [31:0] seedsr = w_nul ? 32'h7FFFFFFF
                       : w_sch[6] ? w_seed << w_neg[4:0] : w_sch[5] ? w_seed >> 31 : w_seed >> w_sch[4:0];
    assign w_u0 = w_sds ? seedsr : w_r0;
    assign w_u1 = w_r1;

    // W voert meteen uit, ook als X2 op het geheugen wacht. Anders zou lezen van de Pixel Engine-toestand een step ervoor missen,
    // want die lezing houdt zelf alles stil.

    wire commit = w_v && !w_uit;
    always @(posedge clk) w_uit <= !rst && !adv;
    assign gw_even = commit && w_ge;
    assign gw_odd  = commit && w_go;
    assign gw_row  = w_d[6:1];
    assign gw_deven = w_u0;
    assign gw_dodd  = w_qo;
    assign eng_valid = commit && w_eng;
    assign eng_insn = w_ir;
    assign eng_beat = w_beat;
    assign eng_a0 = w_a0;
    assign eng_a1 = w_a1;
    assign eng_b0 = w_b0;
    assign eng_b1 = w_b1;
    assign fout_push = commit && w_we && w_d == 8'd33;
    assign fout_data = w_u0;

    always @(posedge clk) begin
        if (rst) begin cnt_k <= 0; cnt_ok <= 0; end
        else if (eng_valid && w_beat == 0) casez (w_ir[31:24])
            8'hD7, 8'hDF: begin cnt_k <= w_a0[31:16]; cnt_ok <= 1; end                        // step cnt, stepv cnt
            8'hE0: cnt_ok <= 0;                                                              // drawp
            8'hE1: cnt_k <= 0;                                                               // rdrawp tekent alles
            8'b1111_00??, 8'b1111_10??, 8'b1111_110?:                                        // draw1-draw5, rdraw1-rdraw5
                if (!cnt_k[15] && cnt_k != 0 && drawctl[3:0] != 4'd11) cnt_k <= w_ir[24] ? 16'd0 : cnt_k - 16'd1;
            default: ;
        endcase
    end

    always @(posedge clk) begin
        if (rst) begin
            seg <= 0; flag <= 32'h8; timer <= 0; drawctl <= 0; riscintr <= 0;       // ICacheOff [S] 3.2
        end else begin
            timer <= timer + 32'd1;
            if (clr_signal) flag[0] <= 1'b0;
            if (commit && w_we && !w_d[7]) case (w_d)
                8'd35: seg <= w_u0[15:0] & 16'h7777;
                8'd37: flag <= {31'b0, flag[0]} | (w_u0 & 32'h400000F9);            // [S] tabel 3.2
                8'd39: timer <= w_u0;
                8'd40: drawctl <= w_u0;
                8'd47: riscintr <= {10'b0, w_u0[21:16], riscintr[15:0] & ~{10'b0, w_u0[5:0]}};   // [S] 3.6
                default: ;
            endcase
        end
    end
endmodule
`default_nettype wire
