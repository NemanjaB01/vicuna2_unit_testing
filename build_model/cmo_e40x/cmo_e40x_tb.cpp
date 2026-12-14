#include <cstdint>
#include <iostream>
#include <memory>
#include <string>
#include <vector>

#include "Vcmo_e40x_top.h"
#include "verilated.h"

using Program = std::vector<uint32_t>;

enum Reg : uint32_t { X0 = 0, X1 = 1, X5 = 5, X6 = 6, X7 = 7 };

static uint32_t i_type(int32_t imm, uint32_t rs1, uint32_t f3, uint32_t rd, uint32_t opcode)
{
    return (static_cast<uint32_t>(imm) << 20) | (rs1 << 15) | (f3 << 12) | (rd << 7) | opcode;
}

static uint32_t lui(uint32_t rd, uint32_t imm20)              { return (imm20 << 12) | (rd << 7) | 0x37; }
static uint32_t addi(uint32_t rd, uint32_t rs1, int32_t imm)  { return i_type(imm, rs1, 0, rd, 0x13); }
static uint32_t ori(uint32_t rd, uint32_t rs1, int32_t imm)   { return i_type(imm, rs1, 6, rd, 0x13); }
static uint32_t lw(uint32_t rd, uint32_t rs1)                 { return i_type(0, rs1, 2, rd, 0x03); }
static uint32_t sw_zero(uint32_t rs1)                         { return (rs1 << 15) | (2 << 12) | 0x23; }

// The offset must be a multiple of 32
static uint32_t prefetch_i(uint32_t rs1, int32_t offset)      { return ori(X0, rs1, offset | 0); }
static uint32_t prefetch_r(uint32_t rs1, int32_t offset)      { return ori(X0, rs1, offset | 1); }
static uint32_t prefetch_w(uint32_t rs1, int32_t offset)      { return ori(X0, rs1, offset | 3); }

static uint32_t cbo_inval(uint32_t rs1)                       { return i_type(0, rs1, 2, 0, 0x0f); }
static uint32_t cbo_clean(uint32_t rs1)                       { return i_type(1, rs1, 2, 0, 0x0f); }
static uint32_t cbo_flush(uint32_t rs1)                       { return i_type(2, rs1, 2, 0, 0x0f); }
static uint32_t cbo_zero(uint32_t rs1)                        { return i_type(4, rs1, 2, 0, 0x0f); }

static constexpr uint32_t BEQ_SKIP_ONE  = 0x00000463;  // beq x0, x0, +8 (always taken)
static constexpr uint32_t JUMP_TO_SELF  = 0x0000006f;
static constexpr uint32_t MRET          = 0x30200073;
static constexpr uint32_t CSRW_MIE_X6   = 0x30431073;  // csrw mie, x6
static constexpr uint32_t ENABLE_MIE    = 0x30046073;  // csrsi mstatus, 8

static constexpr uint32_t BOOT_ADDR = 0x80;
static constexpr uint32_t TRAP_ADDR = 0x00;
static constexpr uint32_t LOAD_DATA = 0x2000;

struct Event {
    std::string kind;
    uint32_t    addr;
    bool operator==(const Event& o) const { return kind == o.kind && addr == o.addr; }
};

struct Config {
    int mem_latency = 1;  // cycles from data request to response
    int cache_stall = 0;  // cycles before the cache accepts a request
    int irq_cycle   = -1; // raise one interrupt in this cycle
};

struct Result {
    std::vector<Event> events;
    int                traps = 0;
};

static const char* const CMO_NAME[8] = {
    "prefetch.r", "prefetch.w", "clean", "flush", "inval", "zero", "op6", "op7"};

static Result run(const Program& program, const Config& cfg)
{
    static constexpr int RESET_CYCLES  = 5;
    static constexpr int TOTAL_CYCLES  = 400;
    static constexpr int CACHE_LATENCY = 4;

    auto   dut = std::make_unique<Vcmo_e40x_top>();
    Result res;
    int    data_cnt = 0, cache_cnt = 0, stall_cnt = 0;

    for (int cycle = 0; cycle < TOTAL_CYCLES; cycle++) {
        if (cycle == cfg.irq_cycle) dut->irq_i = 1;
        dut->rst_ni            = (cycle >= RESET_CYCLES);
        dut->data_gnt_i        = (data_cnt == 0);
        dut->cache_req_ready_i = (stall_cnt >= cfg.cache_stall);
        dut->clk_i             = 0;
        dut->eval();

        // Sample the outputs before the rising edge
        const bool     instr_req  = dut->rst_ni && dut->instr_req_o;
        const uint32_t instr_addr = dut->instr_addr_o;
        const bool     data_req   = dut->rst_ni && dut->data_req_o && dut->data_gnt_i;
        const bool     cache_req  = dut->cache_req_valid_o && dut->cache_req_ready_i;
        const bool     blocking   = cache_req && dut->cache_req_op_o >= 2;

        if (data_req)  res.events.push_back({dut->data_we_o ? "store" : "load", dut->data_addr_o});
        if (cache_req) res.events.push_back({CMO_NAME[dut->cache_req_op_o], dut->cache_req_addr_o});
        stall_cnt = (dut->cache_req_valid_o && !cache_req) ? stall_cnt + 1 : 0;

        if (instr_req && instr_addr == TRAP_ADDR) {
            res.traps++;
            dut->irq_i = 0;
        }

        dut->clk_i = 1;
        dut->eval();

        // Memory and cache responses for the next cycle
        const uint32_t index = (instr_addr - BOOT_ADDR) / 4;
        dut->instr_rvalid_i  = instr_req;
        dut->instr_rdata_i   = (instr_addr == TRAP_ADDR)                              ? MRET
                             : (instr_addr >= BOOT_ADDR && index < program.size())    ? program[index]
                                                                                      : JUMP_TO_SELF;

        if (data_req) data_cnt = cfg.mem_latency; else if (data_cnt > 0) data_cnt--;
        dut->data_rvalid_i = (data_cnt == 1);
        dut->data_rdata_i  = LOAD_DATA;

        // A prefetch completes when it is accepted and gets no response
        if (blocking) cache_cnt = CACHE_LATENCY; else if (cache_cnt > 0) cache_cnt--;
        dut->cache_rsp_valid_i = (cache_cnt == 1);
    }
    return res;
}

static int passed = 0, failed = 0;

static void print_events(const char* label, const std::vector<Event>& events)
{
    static constexpr size_t MAX_PRINTED = 10;
    std::cout << "      " << label << " (" << events.size() << "):";
    for (size_t i = 0; i < events.size() && i < MAX_PRINTED; i++)
        std::cout << " " << events[i].kind << "@0x" << std::hex << events[i].addr << std::dec;
    std::cout << (events.size() > MAX_PRINTED ? " ...\n" : "\n");
}

static bool check_run(const Program& program, const std::vector<Event>& expected,
                      int expected_traps, const Config& cfg)
{
    const Result res = run(program, cfg);
    if (res.events == expected && res.traps == expected_traps) { passed++; return true; }

    failed++;
    std::cout << "    failed with mem_latency=" << cfg.mem_latency << " cache_stall=" << cfg.cache_stall
              << " irq_cycle=" << cfg.irq_cycle << "\n";
    print_events("expected", expected);
    print_events("observed", res.events);
    if (res.traps != expected_traps)
        std::cout << "      expected " << expected_traps << " trap(s), observed " << res.traps << "\n";
    return false;
}

// Runs a program for several memory latencies and cache delays
static void test(const std::string& name, const Program& program, const std::vector<Event>& expected)
{
    bool ok = true;
    for (int mem_latency : {1, 2, 3, 6, 12})
        for (int cache_stall : {0, 1, 7}) {
            Config cfg;
            cfg.mem_latency = mem_latency;
            cfg.cache_stall = cache_stall;
            ok = ok && check_run(program, expected, 0, cfg);
        }
    std::cout << (ok ? "PASS  " : "FAIL  ") << name << "\n";
}

// Repeats a program with one interrupt in every possible cycle. An interrupted
// instruction is either completed or killed and executed again after mret, so
// the memories and the cache must always see the same requests.
static void test_interrupts(const std::string& name, const Program& body, const std::vector<Event>& expected)
{
    Program program = {lui(X6, 1), addi(X6, X6, -2048), CSRW_MIE_X6, ENABLE_MIE};
    program.insert(program.end(), body.begin(), body.end());

    bool ok = true;
    for (int mem_latency : {1, 2, 6, 12})
        for (int irq_cycle = 10; irq_cycle < 120 && ok; irq_cycle++) {
            Config cfg;
            cfg.mem_latency = mem_latency;
            cfg.irq_cycle   = irq_cycle;
            ok = check_run(program, expected, 1, cfg);
        }
    std::cout << (ok ? "PASS  " : "FAIL  ") << name << "\n";
}

int main()
{
    const uint32_t BASE = lui(X5, 1);  // x5 = 0x1000

    // Every operation reaches the cache with the correct address
    test("prefetch.r",                 {BASE, prefetch_r(X5, 64)},  {{"prefetch.r", 0x1040}});
    test("prefetch.w",                 {BASE, prefetch_w(X5, 64)},  {{"prefetch.w", 0x1040}});
    test("prefetch.r negative offset", {BASE, prefetch_r(X5, -64)}, {{"prefetch.r", 0x0fc0}});
    test("cbo.clean",                  {BASE, cbo_clean(X5)},       {{"clean", 0x1000}});
    test("cbo.flush",                  {BASE, cbo_flush(X5)},       {{"flush", 0x1000}});
    test("cbo.inval",                  {BASE, cbo_inval(X5)},       {{"inval", 0x1000}});
    test("cbo.zero",                   {BASE, cbo_zero(X5)},        {{"zero", 0x1000}});

    // Order between CMOs and normal memory accesses
    test("prefetch then load",  {BASE, prefetch_r(X5, 64), lw(X7, X5)},   {{"prefetch.r", 0x1040}, {"load", 0x1000}});
    test("prefetch then store", {BASE, prefetch_w(X5, 64), sw_zero(X5)},  {{"prefetch.w", 0x1040}, {"store", 0x1000}});
    test("clean then store",    {BASE, cbo_clean(X5), sw_zero(X5)},       {{"clean", 0x1000}, {"store", 0x1000}});
    test("store then flush",    {BASE, sw_zero(X5), cbo_flush(X5)},       {{"store", 0x1000}, {"flush", 0x1000}});
    test("several CMOs in a row",
         {BASE, prefetch_r(X5, 0), prefetch_r(X5, 64), cbo_clean(X5), prefetch_w(X5, 128), cbo_zero(X5)},
         {{"prefetch.r", 0x1000}, {"prefetch.r", 0x1040}, {"clean", 0x1000}, {"prefetch.w", 0x1080}, {"zero", 0x1000}});

    test("base address from load", {BASE, lw(X5, X5), prefetch_r(X5, 64)}, {{"load", 0x1000}, {"prefetch.r", 0x2040}});

    // Instructions that must not reach the coprocessor
    test("CMO after taken branch is not executed",
         {BASE, BEQ_SKIP_ONE, cbo_zero(X5), prefetch_r(X5, 64)}, {{"prefetch.r", 0x1040}});
    test("ori with rd != x0 stays in the core",
         {BASE, ori(X1, X5, 1), addi(X1, X1, -1), sw_zero(X1)},  {{"store", 0x1000}});
    test("prefetch.i stays a no-op", {BASE, prefetch_i(X5, 64), sw_zero(X5)}, {{"store", 0x1000}});

    test_interrupts("interrupt in every cycle",
         {BASE, lw(X7, X5), prefetch_r(X5, 64), lw(X7, X5), prefetch_w(X5, 64), cbo_clean(X5), sw_zero(X5)},
         {{"load", 0x1000}, {"prefetch.r", 0x1040}, {"load", 0x1000}, {"prefetch.w", 0x1040}, {"clean", 0x1000}, {"store", 0x1000}});

    std::cout << "\n" << passed << " runs passed, " << failed << " runs failed\n";
    return failed ? 1 : 0;
}
