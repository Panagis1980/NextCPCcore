// Gate-level simulation driver (Verilator) for the CPC 6128 core (RTL or netlist).
//   gls FRAMES OUTDIR [resource FILE PAGE]...
// Clocks (unit u = 1/4320 MHz): ck16 16 MHz (half 135u), pix 27 MHz (half 80u),
// pix_ph = pix delayed by 13u (3.0 ns), tmds 135 MHz (half 16u, only with GLS_TMDS=1). SRAM: 2M x 16, loaded like the Next firmware
// (16 KiB pages, byte address = page * 16384 + offset, even bytes on D7:0).
// Output: OUTDIR/raw_NNN.ppm, one per VGA frame (vsync to vsync, all pixels
// from hsync to hsync), and gls_log.txt lines on stdout.
#include "Vgls_tb.h"
#include "Vgls_tb___024root.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

#define U_MHZ 4320ull
static std::vector<uint16_t> sram(1 << 21, 0);

static void load(const char *file, int page) {
    FILE *f = fopen(file, "rb");
    if (!f) { fprintf(stderr, "cannot open %s\n", file); exit(1); }
    uint32_t a = page * 16384u;
    int c, n = 0;
    while ((c = fgetc(f)) != EOF) {
        uint16_t &w = sram[(a >> 1) & 0x1FFFFF];
        if (a & 1) w = (w & 0x00FF) | (c << 8); else w = (w & 0xFF00) | c;
        a++; n++;
    }
    fclose(f);
    printf("loaded %s: %d bytes at page %d\n", file, n, page);
}

int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    if (argc < 3) { fprintf(stderr, "usage: gls FRAMES OUTDIR [resource FILE PAGE]...\n"); return 1; }
    int frames = atoi(argv[1]);
    std::string out = argv[2];
    for (int i = 3; i + 2 < argc; i += 3)
        if (!strcmp(argv[i], "resource")) load(argv[i + 1], atoi(argv[i + 2]));
    bool tmds = getenv("GLS_TMDS") && atoi(getenv("GLS_TMDS"));

    Vgls_tb *t = new Vgls_tb;
    t->pll_clk = 0; t->pll_locked = 0; t->sram_drive = 0; t->sram_q = 0;
    t->keyb_col = 0x7F; t->key_on = 0; t->key_r = 0; t->key_c = 0; t->key_ss = 0;
    // GLS_TYPE="text" ('"' = symbol shift + P) typed on the membrane from frame GLS_TYPE_AT (default 100):
    // each key held 3 frames, then released 3 frames ('~' = ENTER)
    const char *type = getenv("GLS_TYPE");
    int type_at = getenv("GLS_TYPE_AT") ? atoi(getenv("GLS_TYPE_AT")) : 100;
    static const char *zx_rows[8] = {"^zxcv", "asdfg", "qwert", "12345", "09876", "poiuy", "~lkjh", " #mnb"}; t->ps2_clk_drv0 = 0; t->ps2_dat_drv0 = 0;
    t->eval();

    // clock state: period halves and next toggle times
    const uint64_t half[4] = {135, 80, 80, 16};
    uint64_t next[4] = {135, 80, 93, 16};
    uint64_t now = 0;
    uint64_t lock_at = U_MHZ * 20;     // 20 us after start: PLL locked
    int frame = 0, prev_hs = 1, prev_vs = 1;
    uint8_t lo_r = 0, lo_g = 0, lo_b = 0;
    std::vector<uint8_t> line;
    std::vector<std::vector<uint8_t>> lines;
    uint64_t sram_reads = 0, sram_writes = 0, last_report = 0;

    while (frame < frames) {
        uint64_t tn = UINT64_MAX;
        for (int i = 0; i < 4; i++) if ((i != 3 || tmds) && next[i] < tn) tn = next[i];
        now = tn;
        if (!t->pll_locked && now >= lock_at) t->pll_locked = 1;
        int rose = 0, fell = 0;
        for (int i = 0; i < 4; i++) {
            if ((i == 3 && !tmds) || next[i] != now) continue;
            int bit = 1 << i;
            if (t->pll_clk & bit) { t->pll_clk &= ~bit; fell |= bit; } else { t->pll_clk |= bit; rose |= bit; }
            next[i] += half[i];
        }
        static long steps = getenv("GLS_STEPS") ? atol(getenv("GLS_STEPS")) : 0;
        if (steps > 0) { steps--; printf("now=%llu clk=%x locked=%d\n", (unsigned long long)now, t->pll_clk, t->pll_locked); fflush(stdout); }
        t->eval();
        // SRAM model on the pins (asynchronous, settled before the next edge)
        bool cs = !t->ram_cs_n, we = !t->ram_we_n, oe = !t->ram_oe_n;
        uint32_t a = t->ram_addr & 0x1FFFFF;
        if (cs && we) {
            uint16_t d = t->ram_d, &w = sram[a];
            uint16_t nw = w;
            if (!t->ram_lb_n) nw = (nw & 0xFF00) | (d & 0x00FF);
            if (!t->ram_ub_n) nw = (nw & 0x00FF) | (d & 0xFF00);
            if (nw != w || (rose & 1)) sram_writes += (rose & 1);
            w = nw;
        }
        bool drive = cs && oe && !we;
        uint16_t q = drive ? sram[a] : 0;
        if (drive != (bool)t->sram_drive || q != t->sram_q) {
            t->sram_drive = drive; t->sram_q = q;
            t->eval();
        }
        if (drive && (rose & 1)) sram_reads++;
        static long trace = getenv("GLS_TRACE") ? atol(getenv("GLS_TRACE")) : 0;
        static uint32_t last_a = 0xFFFFFFFF;
        static int last_ctl = -1;
        if (trace > 0 && (rose & 1)) {
            int ctl = (t->ram_cs_n << 4) | (t->ram_oe_n << 3) | (t->ram_we_n << 2) | (t->ram_ub_n << 1) | t->ram_lb_n;
            if (a != last_a || ctl != last_ctl) {
                printf("t=%.3fus a=%06X(byte %06X) cs%d oe%d we%d ub%d lb%d pins=%04X mem=%04X\n", now / (double)U_MHZ, a,
                       a * 2 + (t->ram_lb_n ? 1 : 0), t->ram_cs_n, t->ram_oe_n, t->ram_we_n, t->ram_ub_n, t->ram_lb_n,
                       t->ram_d, sram[a]);
                last_a = a; last_ctl = ctl; trace--;
            }
        }

        // VGA capture: low nibbles on the pix_ph rising edge, high on the falling edge
        if (rose & 4) { lo_r = t->r; lo_g = t->g; lo_b = t->b; }
        if (fell & 4) {
            line.push_back((t->r << 4) | lo_r);
            line.push_back((t->g << 4) | lo_g);
            line.push_back((t->b << 4) | lo_b);
        }
        if (rose & 2) {
            int hs = t->hs, vs = t->vs;
            if (prev_hs && !hs) { lines.push_back(line); line.clear(); }
            if (prev_vs && !vs) {
                size_t w = 0;
                for (auto &l : lines) if (l.size() > w) w = l.size();
                char fn[512];
                snprintf(fn, sizeof fn, "%s/raw_%03d.ppm", out.c_str(), frame);
                FILE *f = fopen(fn, "wb");
                fprintf(f, "P6\n%zu %zu\n255\n", w / 3, lines.size());
                for (auto &l : lines) { l.resize(w, 0); fwrite(l.data(), 1, w, f); }
                fclose(f);
                printf("frame %d: %zu x %zu at %.3f ms, sram reads %llu writes %llu%s\n", frame, w / 3, lines.size(),
                       now / (U_MHZ * 1000.0), (unsigned long long)sram_reads, (unsigned long long)sram_writes,
                       t->icap_wr ? " ICAP WRITE" : "");
                fflush(stdout);
                lines.clear();
                frame++;
                if (type) {
                    int k = frame - type_at;
                    t->key_on = 0; t->key_ss = 0;
                    if (k >= 0 && (size_t)(k / 6) < strlen(type) && k % 6 < 3) {
                        char ch = type[k / 6];
                        if (ch == '"') { ch = 'p'; t->key_ss = 1; }     // symbol shift + P
                        for (int r = 0; r < 8; r++)
                            for (int c = 0; c < 5; c++)
                                if (zx_rows[r][c] == ch) { t->key_on = 1; t->key_r = r; t->key_c = c; }
                    }
                }
            }
            prev_hs = hs; prev_vs = vs;
        }
        if (now - last_report > U_MHZ * 100000) {  // every 100 ms of sim time
            last_report = now;
        }
    }
    t->final();
    delete t;
    return 0;
}
