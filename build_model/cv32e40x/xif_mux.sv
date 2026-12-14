// Shares the core's XIF between Vicuna and the CMO coprocessor.
//
// ISSUE  : the CMO coprocessor sees every instruction. If it does not accept
//          it, the instruction goes to Vicuna.
// COMMIT : sent only to the coprocessor that owns the ID.
// RESULT : taken in commit order, so the core gets results in program order.

module xif_mux #(
    parameter int unsigned ID_W = 4
) (
    input  logic            clk_i,
    input  logic            rst_ni,

    // ISSUE
    input  logic            issue_valid_i,
    input  logic [ID_W-1:0] issue_id_i,
    output logic            issue_ready_o,
    output logic            issue_sel_cmo_o,
    input  logic            cmo_issue_ready_i,
    input  logic            cmo_issue_accept_i,
    output logic            vec_issue_valid_o,
    input  logic            vec_issue_ready_i,

    // COMMIT
    input  logic            commit_valid_i,
    input  logic [ID_W-1:0] commit_id_i,
    input  logic            commit_kill_i,
    output logic            cmo_commit_valid_o,
    output logic            vec_commit_valid_o,

    // RESULT
    output logic            result_valid_o,
    input  logic            result_ready_i,
    output logic            result_sel_cmo_o,
    input  logic            cmo_result_valid_i,
    output logic            cmo_result_ready_o,
    input  logic            vec_result_valid_i,
    output logic            vec_result_ready_o
);

    assign issue_sel_cmo_o   = cmo_issue_accept_i;
    assign vec_issue_valid_o = issue_valid_i & ~issue_sel_cmo_o;
    assign issue_ready_o     = issue_sel_cmo_o ? cmo_issue_ready_i : vec_issue_ready_i;

    // Owner of each ID: 1 = CMO, 0 = Vicuna
    logic [2**ID_W-1:0] owner_q;
    logic               issue_fire;
    logic               commit_cmo;

    assign issue_fire = issue_valid_i & issue_ready_o;

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni)         owner_q             <= '0;
        else if (issue_fire) owner_q[issue_id_i] <= issue_sel_cmo_o;
    end

    // The commit can arrive in the same cycle as the issue handshake
    assign commit_cmo = (issue_fire && (issue_id_i == commit_id_i)) ? issue_sel_cmo_o
                                                                    : owner_q[commit_id_i];
    assign cmo_commit_valid_o = commit_valid_i &  commit_cmo;
    assign vec_commit_valid_o = commit_valid_i & ~commit_cmo;

    // FIFO with the owner of each committed instruction
    logic [3:0] fifo_q;
    logic [1:0] wr_q, rd_q;
    logic [2:0] cnt_q;
    logic       push, pop, pending;

    assign push    = commit_valid_i & ~commit_kill_i;
    assign pop     = result_valid_o & result_ready_i;
    assign pending = (cnt_q != 0);

    always_ff @(posedge clk_i or negedge rst_ni) begin
        if (!rst_ni) begin
            fifo_q <= '0;
            wr_q   <= '0;
            rd_q   <= '0;
            cnt_q  <= '0;
        end else begin
            if (push) begin
                fifo_q[wr_q] <= commit_cmo;
                wr_q         <= wr_q + 2'd1;
            end
            if (pop) rd_q <= rd_q + 2'd1;
            cnt_q <= cnt_q + 3'(push) - 3'(pop);
        end
    end

    assign result_sel_cmo_o   = fifo_q[rd_q];
    assign cmo_result_ready_o = result_ready_i & pending &  result_sel_cmo_o;
    assign vec_result_ready_o = result_ready_i & pending & ~result_sel_cmo_o;
    assign result_valid_o     = pending & (result_sel_cmo_o ? cmo_result_valid_i : vec_result_valid_i);

    assert property (@(posedge clk_i) disable iff (!rst_ni) !(push && cnt_q == 3'd4))
        else $error("xif_mux: owner FIFO overflow");

endmodule
