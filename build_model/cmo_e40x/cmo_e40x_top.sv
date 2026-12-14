// CV32E40X core + CMO coprocessor, without Vicuna.

module cmo_e40x_top (
    input  logic        clk_i,
    input  logic        rst_ni,
    input  logic        irq_i,

    // Instruction memory
    output logic        instr_req_o,
    output logic [31:0] instr_addr_o,
    input  logic        instr_rvalid_i,
    input  logic [31:0] instr_rdata_i,

    // Data memory
    output logic        data_req_o,
    output logic        data_we_o,
    output logic [31:0] data_addr_o,
    input  logic        data_gnt_i,
    input  logic        data_rvalid_i,
    input  logic [31:0] data_rdata_i,

    // Cache management requests
    output logic        cache_req_valid_o,
    output logic [2:0]  cache_req_op_o,
    output logic [31:0] cache_req_addr_o,
    input  logic        cache_req_ready_i,
    input  logic        cache_rsp_valid_i
);

    localparam int unsigned X_NUM_RS = 3;

    if_xif #(.X_NUM_RS(X_NUM_RS)) xif ();

    cv32e40x_core #(
        .X_EXT               ( 1              ),
        .X_NUM_RS            ( X_NUM_RS       )
    ) i_core (
        .clk_i               ( clk_i          ),
        .rst_ni              ( rst_ni         ),
        .scan_cg_en_i        ( 1'b0           ),
        .boot_addr_i         ( 32'h0000_0080  ),
        .mtvec_addr_i        ( '0             ),
        .dm_exception_addr_i ( '0             ),
        .dm_halt_addr_i      ( '0             ),
        .mhartid_i           ( '0             ),
        .mimpid_patch_i      ( '0             ),

        .instr_req_o         ( instr_req_o    ),
        .instr_gnt_i         ( 1'b1           ),
        .instr_rvalid_i      ( instr_rvalid_i ),
        .instr_addr_o        ( instr_addr_o   ),
        .instr_rdata_i       ( instr_rdata_i  ),
        .instr_err_i         ( 1'b0           ),

        .data_req_o          ( data_req_o     ),
        .data_gnt_i          ( data_gnt_i     ),
        .data_rvalid_i       ( data_rvalid_i  ),
        .data_addr_o         ( data_addr_o    ),
        .data_we_o           ( data_we_o      ),
        .data_rdata_i        ( data_rdata_i   ),
        .data_err_i          ( 1'b0           ),
        .data_exokay_i       ( 1'b0           ),

        .xif_compressed_if   ( xif            ),
        .xif_issue_if        ( xif            ),
        .xif_commit_if       ( xif            ),
        .xif_mem_if          ( xif            ),
        .xif_mem_result_if   ( xif            ),
        .xif_result_if       ( xif            ),

        // Bit 11 is the machine external interrupt
        .irq_i               ( {20'b0, irq_i, 11'b0} ),
        .clic_irq_i          ( '0             ),
        .clic_irq_id_i       ( '0             ),
        .clic_irq_level_i    ( '0             ),
        .clic_irq_priv_i     ( '0             ),
        .clic_irq_shv_i      ( '0             ),

        .fencei_flush_ack_i  ( 1'b1           ),
        .debug_req_i         ( 1'b0           ),
        .fetch_enable_i      ( 1'b1           )
    );

    cmo_integration_top i_cmo (
        .clk_i               ( clk_i                     ),
        .rst_ni              ( rst_ni                    ),

        // ISSUE
        .issue_valid_i       ( xif.issue_valid           ),
        .issue_instr_i       ( xif.issue_req.instr       ),
        .issue_mode_i        ( xif.issue_req.mode        ),
        .issue_id_i          ( xif.issue_req.id          ),
        .issue_rs1_i         ( xif.issue_req.rs[0]       ),
        .issue_rs1_valid_i   ( xif.issue_req.rs_valid[0] ),
        .issue_ready_o       ( xif.issue_ready           ),
        .issue_accept_o      ( xif.issue_resp.accept     ),
        .issue_writeback_o   ( xif.issue_resp.writeback  ),
        .issue_dualwrite_o   ( xif.issue_resp.dualwrite  ),
        .issue_dualread_o    ( xif.issue_resp.dualread   ),
        .issue_loadstore_o   ( xif.issue_resp.loadstore  ),
        .issue_exc_o         ( xif.issue_resp.exc        ),

        // COMMIT
        .commit_valid_i      ( xif.commit_valid          ),
        .commit_id_i         ( xif.commit.id             ),
        .commit_kill_i       ( xif.commit.commit_kill    ),

        // RESULT
        .result_ready_i      ( xif.result_ready          ),
        .result_valid_o      ( xif.result_valid          ),
        .result_id_o         ( xif.result.id             ),
        .result_data_o       ( xif.result.data           ),
        .result_rd_o         ( xif.result.rd             ),
        .result_we_o         ( xif.result.we             ),
        .result_exc_o        ( xif.result.exc            ),
        .result_exccode_o    ( xif.result.exccode        ),
        .result_error_o      ( xif.result.err            ),
        .result_dbg_o        ( xif.result.dbg            ),

        .cmo_req_id_o        (                           ),
        .cmo_req_mode_o      (                           ),

        .cache_req_valid_o   ( cache_req_valid_o         ),
        .cache_req_ready_i   ( cache_req_ready_i         ),
        .cache_req_addr_o    ( cache_req_addr_o          ),
        .cache_req_op_o      ( cache_req_op_o            ),
        .cache_rsp_valid_i   ( cache_rsp_valid_i         ),
        .cache_rsp_exc_i     ( 1'b0                      ),
        .cache_rsp_exccode_i ( '0                        ),
        .cache_rsp_error_i   ( 1'b0                      )
    );

    // Not used by the CMO coprocessor
    assign xif.compressed_ready    = 1'b0;
    assign xif.compressed_resp     = '0;
    assign xif.mem_valid           = 1'b0;
    assign xif.mem_req             = '0;
    assign xif.issue_resp.ecswrite = 1'b0;
    assign xif.result.ecsdata      = '0;
    assign xif.result.ecswe        = '0;

endmodule
