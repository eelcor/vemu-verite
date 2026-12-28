// geheugen.sv - instructiecache, datacache met storerij, verdeler van de geheugenpoort en blok-RAM.
//
// Geheugenpoort (m_): m_req met m_gnt = aangenomen. Leesgegevens komen later terug met m_rv, in dezelfde volgorde; er mogen er meer tegelijk
// onderweg zijn. Schrijven heeft geen antwoord. Alles wat later aangenomen is, ziet wat eerder geschreven is.
`default_nettype none

// Instructiecache: direct afgebeeld, regels van 32 bytes. [A] De grootte en de indeling staan niet in de specificatie.
// Een misser haalt de hele regel op, te beginnen met het gevraagde woord. uit = ICacheOff: altijd missen [S] 3.2; de inhoud vervalt dan [A].
// Schrijven door de kern werkt de cache niet bij [A]: nieuwe code laden hoort met ICacheOff = 1.
module vrt_icache #(parameter LOG = 12) (
    input  wire         clk, rst, uit,
    input  wire         req,                    // één cyclus; de volgende aanvraag komt op zijn vroegst samen met ack
    input  wire  [31:0] addr,
    output wire         ack,
    output wire  [31:0] data,
    output wire         m_req,
    output wire  [31:0] m_addr,
    input  wire         m_gnt, m_rv,
    input  wire  [63:0] m_rdata,
    output wire         rust
);
    localparam N = 1 << (LOG - 5);
    reg  [63:0] ram [0:4 * N - 1];
    reg  [31:LOG] tag [0:N - 1];
    reg  [N-1:0] geldig;
    reg  [31:0] p;                                           // gevraagd adres
    reg         w_v;                                         // aanvraag wacht op opzoeken
    reg         z_v, z_al, z_g;                              // opgezocht; staat zeker in de RAM (regel wordt nog gevuld); regel geldig
    reg  [63:0] z_d;
    reg  [31:LOG] z_t;
    reg         bezig, enkel, weg;                           // vullen; alleen dit woord (cache uit); regel niet geldig maken
    reg  [31:3] f;                                           // eerste woord van de vulling
    reg  [2:0]  n_req, n_in;
    reg  [3:0]  heb;
    wire [2:0]  n_tot = enkel ? 3'd1 : 3'd4;

    wire        vraag = req || w_v;
    wire [31:0] a = w_v ? p : addr;                          // zolang er een aanvraag wacht komt er geen nieuwe; zo hangt het leesadres niet van ack af
    wire        al = bezig && !enkel && a[31:5] == f[31:5] && heb[a[4:3]];
    wire        zoek = vraag && !uit && (!bezig || al);
    wire        raak = z_v && (z_al || (z_g && z_t == p[31:LOG]));
    wire        mis = z_v && !raak;
    wire        los = vraag && uit && !bezig;
    wire        eerste = bezig && m_rv && n_in == 0;
    wire [1:0]  in_w = f[4:3] + n_in[1:0], req_w = f[4:3] + n_req[1:0];
    wire [63:0] d = z_v ? z_d : m_rdata;                     // tijdens het opzoeken kan er geen antwoord uit het geheugen voor dit adres zijn
    assign ack = raak || eerste;
    assign data = p[2] ? d[31:0] : d[63:32];
    assign m_req = bezig && n_req != n_tot;
    assign m_addr = {f[31:5], req_w, 3'b0};
    assign rust = !bezig && !w_v && !z_v;

    always @(posedge clk) begin
        z_d <= ram[a[LOG-1:3]]; z_t <= tag[a[LOG-1:5]];      // altijd lezen; alleen geldig met z_v
        z_g <= geldig[a[LOG-1:5]];
        z_v <= zoek; z_al <= al;
        w_v <= vraag && !zoek && !los;
        if (req) p <= addr;
        if (mis || los) begin
            bezig <= 1; enkel <= los; weg <= los; n_req <= 0; n_in <= 0; heb <= 0;
            f <= los ? a[31:3] : p[31:3];
            if (mis) begin geldig[p[LOG-1:5]] <= 0; tag[p[LOG-1:5]] <= p[31:LOG]; end
        end
        if (m_req && m_gnt) n_req <= n_req + 3'd1;
        if (bezig && m_rv) begin
            if (!enkel) ram[{f[LOG-1:5], in_w}] <= m_rdata;
            heb[in_w] <= 1; n_in <= n_in + 3'd1;
            if (n_in + 3'd1 == n_tot) begin bezig <= 0; if (!weg) geldig[f[LOG-1:5]] <= 1; end
        end
        if (uit) begin geldig <= 0; weg <= 1; end
        if (rst) begin geldig <= 0; z_v <= 0; w_v <= 0; bezig <= 0; end
    end
endmodule

// Datacache: één blok van 16 bytes [S] 2.4, per 8 bytes gevuld, met een rij van 4 stores [A] erachter.
// - pre en lvra halen 8 bytes vooruit op; loopt er al zo'n aanvraag, dan vervalt de nieuwe [A].
// - Een store in het blok maakt het ongeldig [S]. Een engine die in het blok schrijft ook [A].
// - Een load gaat voor op stores met een ander adres en wacht op stores naar hetzelfde dubbelwoord.
module vrt_dcache (
    input  wire         clk, rst,
    input  wire         k_req, k_we, k_pre, k_ra,            // k_ra: load met vooruit ophalen (lvra); k_pre: pre, zonder ack
    input  wire  [31:0] k_addr,
    input  wire  [7:0]  k_be,
    input  wire  [63:0] k_wdata,
    output wire         k_ack,
    output wire  [63:0] k_rdata,
    output wire         l_req,                               // load
    output wire  [31:0] l_addr,
    input  wire         l_gnt, l_rv,
    output wire         h_req,                               // vooruit ophalen
    output wire  [31:0] h_addr,
    input  wire         h_gnt, h_rv,
    input  wire  [63:0] m_rdata,
    output wire         s_req,                               // storerij
    output wire  [31:0] s_addr,
    output wire  [7:0]  s_be,
    output wire  [63:0] s_wdata,
    input  wire         s_gnt,
    input  wire         e_schr,                              // een engine schrijft in dit blok
    input  wire  [31:4] e_blok,
    output wire         rust
);
    reg  [31:4] tag;
    reg  [1:0]  v;
    reg  [63:0] blok [0:1];
    // storerij
    reg  [100:0] rij [0:3];                                  // {adres[31:3], be, data}
    reg  [1:0]  rp, wp;
    reg  [2:0]  aantal;
    reg         st_v;                                        // store wacht op plaats
    reg  [100:0] st;
    wire        push = (k_req && k_we || st_v) && aantal != 3'd4;
    wire [100:0] in = st_v ? st : {k_addr[31:3], k_be, k_wdata};
    assign s_req = aantal != 0;
    assign s_addr[2:0] = 3'b0;
    assign {s_addr[31:3], s_be, s_wdata} = rij[rp];
    reg  [3:0]  zit_l, zit_h;                                // staat dit adres in de rij?
    integer i;
    // load
    reg         l_v, l_open, l_weg;
    reg  [31:3] l_a;
    reg         ack_r;
    reg  [63:0] uit_r;
    // vooruit ophalen
    reg         h_v, h_open, h_weg;
    reg  [31:3] h_a;
    reg  [1:0]  af;
    always @* for (i = 0; i < 4; i = i + 1) begin
        af = i[1:0] - rp;
        zit_l[i] = {1'b0, af} < aantal && rij[i][100:72] == l_a;
        zit_h[i] = {1'b0, af} < aantal && rij[i][100:72] == h_a;
    end
    wire        k_raak = v[k_addr[3]] && tag == k_addr[31:4];
    wire        l_raak = v[l_a[3]] && tag == l_a[31:4], h_raak = v[h_a[3]] && tag == h_a[31:4];
    wire        l_op_h = h_v && h_open && h_a == l_a;        // dit woord is al onderweg
    assign l_req = l_v && !l_open && !l_raak && !l_op_h && zit_l == 0;
    assign l_addr = {l_a, 3'b0};
    assign h_req = h_v && !h_open && !h_raak && zit_h == 0 && (!l_v || l_open);
    assign h_addr = {h_a, 3'b0};
    assign k_ack = ack_r || (l_open && l_rv);
    assign k_rdata = ack_r ? uit_r : m_rdata;
    assign rust = aantal == 0 && !st_v && !l_v && !h_v;

    // schrijfacties die het blok ongeldig maken
    wire        ws = k_req && k_we;
    function raakt(input [31:4] b, input a, input [31:4] x, input c, input [31:4] y);
        raakt = (a && b == x) || (c && b == y);
    endfunction
    wire        weg_t = raakt(tag, ws, k_addr[31:4], e_schr, e_blok);
    wire        weg_l = raakt(l_a[31:4], ws, k_addr[31:4], e_schr, e_blok);
    wire        weg_h = raakt(h_a[31:4], ws, k_addr[31:4], e_schr, e_blok);
    wire        vul_l = l_open && l_rv && !l_weg && !weg_l && l_a[31:24] == 0;
    wire        vul_h = h_open && h_rv && !h_weg && !weg_h;
    wire [31:3] vul_a = vul_l ? l_a : h_a;
    wire [31:3] volg = k_addr[31:3] + {28'b0, k_ra && !k_pre};
    wire        nieuw_h = (k_pre || (k_req && !k_we && k_ra)) && volg[31:24] == 0 && !h_v;

    always @(posedge clk) begin
        ack_r <= 0;
        if (push) begin rij[wp] <= in; wp <= wp + 2'd1; ack_r <= 1; end
        if (s_req && s_gnt) rp <= rp + 2'd1;
        aantal <= aantal + {2'b0, push} - {2'b0, s_req && s_gnt};
        if (k_req && k_we) st <= {k_addr[31:3], k_be, k_wdata};
        st_v <= (st_v || (k_req && k_we)) && !push;

        if (weg_t) v <= 0;
        if (vul_l || vul_h) begin
            tag <= vul_a[31:4]; blok[vul_a[3]] <= m_rdata;
            v <= ((tag == vul_a[31:4] && !weg_t) ? v : 2'b0) | (2'b1 << vul_a[3]);
        end

        if (l_open && l_rv) begin l_v <= 0; l_open <= 0; end                    // de volgende load kan in deze cyclus al komen
        if (k_req && !k_we) begin
            l_a <= k_addr[31:3]; l_weg <= 0; l_open <= 0;
            if (k_raak) begin ack_r <= 1; uit_r <= blok[k_addr[3]]; end else l_v <= 1;
        end
        if (l_v && !l_open && l_raak) begin ack_r <= 1; uit_r <= blok[l_a[3]]; l_v <= 0; end
        if (l_req && l_gnt) l_open <= 1;
        if (l_v && weg_l) l_weg <= 1;
        if (l_v && !l_open && !(l_req && l_gnt)) l_weg <= 0;

        if (nieuw_h) begin h_v <= 1; h_a <= volg; h_open <= 0; h_weg <= 0; end
        else if (h_v) begin
            if (h_req && h_gnt) h_open <= 1;
            else if (!h_open && (h_raak || (l_v && l_a == h_a))) h_v <= 0;       // al aanwezig, of de load haalt het zelf
            if (weg_h && (h_open || (h_req && h_gnt))) h_weg <= 1;
            if (h_open && h_rv) begin h_v <= 0; h_open <= 0; end
        end
        if (rst) begin v <= 0; rp <= 0; wp <= 0; aantal <= 0; st_v <= 0; l_v <= 0; l_open <= 0; h_v <= 0; h_open <= 0; ack_r <= 0; end
    end
endmodule

// Verdeler: load, storerij, instructies, vooruit ophalen, engines [A]. Stores gaan voor op de engines, zodat een draw altijd ziet wat de kern
// ervoor schreef. Buiten de eerste 16 MB: ROM vanaf 0xFFFE0000, de rest leest 0. Dat gaat één voor één, met een leeg geheugenpad.
module vrt_verdeler (
    input  wire         clk, rst,
    input  wire         l_req, s_req, i_req, h_req,
    input  wire  [31:0] l_addr, s_addr, i_addr, h_addr,
    input  wire  [7:0]  s_be,
    input  wire  [63:0] s_wdata,
    output wire         l_gnt, s_gnt, i_gnt, h_gnt, l_rv, i_rv, h_rv,
    output wire  [63:0] rdata,
    input  wire         e_req, e_we,                         // engines: één aanvraag tegelijk open; schrijven is de cyclus erna klaar
    input  wire         e_veel,                              // of: lezen mag doorlopen en schrijven heeft geen ack
    input  wire  [31:0] e_addr,
    input  wire  [7:0]  e_be,
    input  wire  [63:0] e_wdata,
    output wire         e_gnt, e_ack,
    output wire         m_req, m_we,
    output wire  [31:0] m_addr,
    output wire  [7:0]  m_be,
    output wire  [63:0] m_wdata,
    input  wire         m_gnt, m_rv,
    input  wire  [63:0] m_rdata,
    output reg          rom_req,
    output reg   [16:0] rom_addr,
    input  wire         rom_ack,
    input  wire  [63:0] rom_data,
    output wire         rust
);
    localparam L = 2'd0, I = 2'd1, H = 2'd2, E = 2'd3;
    reg  [1:0]  wie [0:7];                                   // voor wie de leesacties onderweg zijn
    reg  [2:0]  rp, wp;
    reg  [3:0]  aantal;
    reg         e_open, e_wack;
    reg         apart, apart_leeg;                           // leesactie buiten het geheugen loopt; niets op dat adres
    reg  [1:0]  apart_wie;

    wire        e_mag = e_req && (!e_open || e_ack);                // bij e_veel staat e_open nooit
    wire [1:0]  keus = l_req ? L : i_req ? I : h_req ? H : E;
    wire        s_nu = !l_req && s_req;
    wire        ie = l_req || s_req || i_req || h_req || e_mag;
    assign m_we = s_nu || (keus == E && !s_nu && e_we);
    assign m_addr = l_req ? l_addr : s_req ? s_addr : i_req ? i_addr : h_req ? h_addr : e_addr;
    assign m_be = s_nu ? s_be : e_be;
    assign m_wdata = s_nu ? s_wdata : e_wdata;
    wire        hoog = m_addr[31:24] != 0;
    wire        mag = !rst && !apart && ie && (m_we || aantal != 4'd8);
    assign m_req = mag && !hoog;
    wire        apart_nu = mag && hoog && aantal == 0;       // schrijven buiten het geheugen heeft geen gevolg
    wire        gnt = (m_req && m_gnt) || apart_nu;
    assign l_gnt = gnt && l_req;
    assign s_gnt = gnt && s_nu;
    assign i_gnt = gnt && !s_nu && keus == I;
    assign h_gnt = gnt && !s_nu && keus == H;
    assign e_gnt = gnt && !s_nu && keus == E;

    wire        a_rv = apart && (apart_leeg || rom_ack);
    wire        rv = m_rv || a_rv;
    wire [1:0]  voor = apart ? apart_wie : wie[rp];
    assign rdata = !apart ? m_rdata : apart_leeg ? 64'd0 : rom_data;
    assign l_rv = rv && voor == L;
    assign i_rv = rv && voor == I;
    assign h_rv = rv && voor == H;
    assign e_ack = e_wack || (rv && voor == E);
    assign rust = aantal == 0 && !apart && !e_open;

    wire        lees_in = m_req && m_gnt && !m_we;
    always @(posedge clk) begin
        rom_req <= apart_nu && !m_we && m_addr[31:17] == 15'h7FFF;
        if (apart_nu) begin rom_addr <= m_addr[16:0]; apart_wie <= keus; apart_leeg <= m_addr[31:17] != 15'h7FFF; end
        apart <= (apart_nu && !m_we) || (apart && !a_rv);
        if (lees_in) begin wie[wp] <= keus; wp <= wp + 3'd1; end
        if (m_rv) rp <= rp + 3'd1;
        aantal <= aantal + {3'b0, lees_in} - {3'b0, m_rv};
        e_wack <= e_gnt && m_we && !e_veel;
        e_open <= (e_gnt && !e_veel) || (e_open && !e_ack);
        if (rst) begin rp <= 0; wp <= 0; aantal <= 0; e_open <= 0; e_wack <= 0; apart <= 0; rom_req <= 0; end
    end
endmodule

// Textuurcache van 2^LOG dubbelwoorden, direct afgebeeld [A]. Blijft geldig over draws heen: hij kijkt mee met iedereen die schrijft.
// zoek met adres; een cyclus later raak (met q) of niet. Een schrijfactie telt twee cycli later mee; een draw die erna komt zoekt altijd later.
// vol: het gelezen woord za erbij zetten, behalve als er sinds het zoeken in geschreven is.
module vrt_texcache #(parameter LOG = 8) (
    input  wire         clk, rst,
    input  wire         alles,                               // iemand buiten de chip schrijft: alles vergeten
    input  wire         k_schr, e_schr,                      // kern en engines schrijven
    input  wire  [31:3] k_a, e_a,
    input  wire         zoek,
    input  wire  [31:3] zoek_a,
    output wire         raak,
    output wire  [63:0] q,
    input  wire         vol,
    input  wire  [63:0] vol_d,
    output reg   [31:3] za
);
    localparam H = LOG + 3, T = 24 - H;                      // alleen de eerste 16 MB
    (* ramstyle = "MLAB, no_rw_check" *) reg [T-1:0] tag_z [0:(1 << LOG) - 1];
    (* ramstyle = "MLAB, no_rw_check" *) reg [T-1:0] tag_k [0:(1 << LOG) - 1];
    (* ramstyle = "MLAB, no_rw_check" *) reg [T-1:0] tag_e [0:(1 << LOG) - 1];
    (* ramstyle = "M20K, no_rw_check" *) reg [63:0] data [0:(1 << LOG) - 1];
    reg  [(1 << LOG) - 1:0] geldig;
    reg         zv, vuil, k1, k2, e1, e2;
    reg  [T-1:0] zt, kt, et;
    reg  [63:0] zd;
    reg  [31:3] k1a, k2a, e1a, e2a;
    wire        nu_vuil = alles || (k1 && k1a == za) || (e1 && e1a == za);
    wire        zet = vol && !vuil && !nu_vuil && za[31:24] == 0;
    assign raak = zv && zt == za[23:H] && za[31:24] == 0;
    assign q = zd;
    always @(posedge clk) begin
        if (zoek) begin
            za <= zoek_a; zv <= geldig[zoek_a[H-1:3]]; zt <= tag_z[zoek_a[H-1:3]]; vuil <= 0;
        end else vuil <= vuil || nu_vuil;
        zd <= data[zoek_a[H-1:3]];
        k1 <= k_schr; k1a <= k_a; k2 <= k1; k2a <= k1a; kt <= tag_k[k1a[H-1:3]];
        e1 <= e_schr; e1a <= e_a; e2 <= e1; e2a <= e1a; et <= tag_e[e1a[H-1:3]];
        if (zet) begin
            tag_z[za[H-1:3]] <= za[23:H]; tag_k[za[H-1:3]] <= za[23:H]; tag_e[za[H-1:3]] <= za[23:H]; data[za[H-1:3]] <= vol_d;
            geldig[za[H-1:3]] <= 1;
        end
        // na het zetten, zodat wissen wint
        if (k2 && k2a[31:24] == 0 && kt == k2a[23:H]) geldig[k2a[H-1:3]] <= 0;
        if (e2 && e2a[31:24] == 0 && et == e2a[23:H]) geldig[e2a[H-1:3]] <= 0;
        if (rst || alles) geldig <= 0;
    end
endmodule

// Videogeheugen in blok-RAM: 2^W dubbelwoorden (19 = 4 MB), elke cyclus een aanvraag, antwoord na LAT cycli.
// Voorbij het einde leest 0 en heeft schrijven geen gevolg, net als in de emulator.
module vrt_blokram #(parameter W = 19, LAT = 3) (
    input  wire         clk, rst,
    input  wire         m_req, m_we,
    input  wire  [31:0] m_addr,
    input  wire  [7:0]  m_be,
    input  wire  [63:0] m_wdata,
    output wire         m_gnt, m_rv,
    output wire  [63:0] m_rdata
);
    reg  [63:0] mem [0:(1 << W) - 1];
    reg  [63:0] d [1:LAT];
    reg  [LAT:1] v;
    wire        erin = m_addr[31:W+3] == 0;
    integer i;
    assign m_gnt = 1'b1;
    assign m_rv = v[LAT];
    assign m_rdata = d[LAT];
    reg  erin_q;
    always @(posedge clk) begin
        if (m_req && m_we && erin) for (i = 0; i < 8; i = i + 1) if (m_be[i]) mem[m_addr[W+2:3]][8 * i +: 8] <= m_wdata[8 * i +: 8];
        d[1] <= mem[m_addr[W+2:3]]; erin_q <= erin;
        for (i = 2; i <= LAT; i = i + 1) d[i] <= (i == 2 && !erin_q) ? 64'd0 : d[i - 1];
        v <= rst ? {LAT{1'b0}} : {v[LAT-1:1], m_req && !m_we};
    end
endmodule
`default_nettype wire
