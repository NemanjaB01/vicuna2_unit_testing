// Copyright TU Wien
// Licensed under the Solderpad Hardware License v2.1, see LICENSE.txt for details
// SPDX-License-Identifier: Apache-2.0 WITH SHL-2.1


module vproc_top import vproc_pkg::*, obi_pkg::*; #(
        parameter int unsigned     ADDR_W        = 32,  // memory bus width in bits
        parameter int unsigned     MEM_W         = 32,  // memory bus width in bits
        parameter int unsigned     VMEM_W        = 32,  // vector memory interface width in bits
        parameter int unsigned     OBI_ID_WIDTH  = 8,   // vector memory interface width in bits
        parameter int unsigned     MEM_PORTS     = 1,
        parameter int unsigned     PORT_QUEUE_DEPTH = 2,
        parameter vreg_type        VREG_TYPE     = VREG_GENERIC,
        parameter mul_type         MUL_TYPE      = MUL_GENERIC
    )(
    // Subsystem Clock - SUBSYSTEM
    input logic clk_i,
    // Asynchronous reset active low - SUBSYSTEM
    input logic rst_ni,

    //////////////////////////////////////////
    //Main Core I DATA
    //////////////////////////////////////////
    output logic               mem_ireq_o,
    input  logic               mem_ignt_i,
    output logic [31:0]        mem_iaddr_o,
    output logic               mem_iid_o,
    input  logic               mem_irvalid_i,
    input  logic               mem_ierr_i,
    input  logic [32  -1:0]    mem_irdata_i,
    input  logic               mem_iid_i,

    //////////////////////////////////////////
    //Main Core D DATA
    //////////////////////////////////////////
    output logic               mem_req_o,
    output logic [31:0]        mem_addr_o,
    output logic               mem_we_o,
    output logic               mem_src_o,
    output logic [MEM_W/8-1:0] mem_be_o,
    output logic [MEM_W  -1:0] mem_wdata_o,
    input  logic               mem_rvalid_i,
    input  logic               mem_wvalid_i,
    input  logic               mem_err_i,
    input  logic               mem_src_i,
    input  logic [MEM_W  -1:0] mem_rdata_i,
    input  logic               mem_gnt_i,
    output logic               mem_id_o,
    input  logic               mem_id_i,

    //////////////////////////////////////////
    //Vector Core Data
    //////////////////////////////////////////
    output logic               vec_mem_req_o [MEM_PORTS-1:0],
    output logic [31:0]        vec_mem_addr_o [MEM_PORTS-1:0],
    output logic               vec_mem_we_o [MEM_PORTS-1:0],
    output logic [MEM_W/8-1:0] vec_mem_be_o [MEM_PORTS-1:0],
    output logic [MEM_W  -1:0] vec_mem_wdata_o [MEM_PORTS-1:0],
    input  logic               vec_mem_rvalid_i [MEM_PORTS-1:0],
    input  logic               vec_mem_err_i [MEM_PORTS-1:0],
    input  logic [MEM_W  -1:0] vec_mem_rdata_i [MEM_PORTS-1:0],
    input  logic               vec_mem_gnt_i [MEM_PORTS-1:0],
    output logic               vec_mem_id_o [MEM_PORTS-1:0],
    input  logic               vec_mem_id_i [MEM_PORTS-1:0],

    input logic                vec_mem_wvalid_i[MEM_PORTS-1:0], //UNUSED

    //////////////////////////////////////////
    //Cache management requests
    //////////////////////////////////////////
    output logic               cache_req_valid_o,
    output logic [2:0]         cache_req_op_o,
    output logic [31:0]        cache_req_addr_o,
    input  logic               cache_req_ready_i,
    input  logic               cache_rsp_valid_i,

    output logic               data_read_o,

    output logic [31:0]        pend_vreg_wr_map_o,

    output logic flush_o,
    output logic                            [           32-1:0] fetch_addr_o,
    output logic log_reg_w_o,
    output logic [           4:0] log_reg_w_addr_o,
    output logic [31:0] log_reg_w_data_o
              
    );
    if ((MEM_W & (MEM_W - 1)) != 0 || MEM_W < 32) begin
        $fatal(1, "The memory bus width MEM_W must be at least 32 and a power of two.  ",
                  "The current value of %d is invalid.", MEM_W);
    end

    ///////////////////////////////////////////////////////////////////////////
    // MAIN CORE INTEGRATION

    // Vector Unit Interface
    localparam X_NUM_RS = 3;
    localparam X_ID_WIDTH = 4;
    localparam X_RFR_WIDTH = 32;
    localparam X_RFW_WIDTH = 32;
    localparam X_MISA = 0;
    vproc_xif #(
        .X_NUM_RS    ( X_NUM_RS    ),
        .X_ID_WIDTH  ( X_ID_WIDTH  ),
        .X_MEM_WIDTH ( VMEM_W      ),
        .X_RFR_WIDTH ( X_RFR_WIDTH ),
        .X_RFW_WIDTH ( X_RFW_WIDTH ),
        .X_MISA      ( X_MISA      )
    ) vcore_xif ();

    localparam OBI_CFG = obi_default_cfg(ADDR_W, VMEM_W, OBI_ID_WIDTH, ObiMinimalOptionalConfig);
    OBI_BUS #(
        .OBI_CFG     ( OBI_CFG   )
    ) vcore_obi_bus [MEM_PORTS-1:0] ();

    
    `ifdef XIF_ON
    localparam bit X_EXT = 1'b1;
    `else
    localparam bit X_EXT = 1'b0;
    `endif

    localparam bit [VLSU_FLAGS_W-1:0] VLSU_FLAGS = (VLSU_FLAGS_W'(1) << VLSU_ALIGNED_UNITSTRIDE);

    localparam bit [BUF_FLAGS_W -1:0] BUF_FLAGS  = (BUF_FLAGS_W'(1) << BUF_DEQUEUE  ) |
                                                  (BUF_FLAGS_W'(1) << BUF_VREG_PEND);

    // eXtension Interface
    if_xif #(
        .X_NUM_RS    ( 3  ),
        .X_MEM_WIDTH ( 32 ),
        .X_RFR_WIDTH ( 32 ),
        .X_RFW_WIDTH ( 32 ),
        .X_MISA      ( 32'b00000000000000000000000000100000 )
    ) host_xif();

    cv32e40x_core #(
        .X_EXT               ( X_EXT         ),
        .X_NUM_RS            ( 3             )
    ) core (
        .clk_i               ( clk_i         ),
        .rst_ni              ( rst_ni        ),
        .scan_cg_en_i        ( 1'b0          ),
        .boot_addr_i         ( 32'h00000080  ),
        .dm_exception_addr_i ( '0            ),
        .dm_halt_addr_i      ( '0            ),
        .mhartid_i           ( '0            ),
        .mimpid_patch_i      ( '0            ),
        .mtvec_addr_i        ( 32'h00000000  ),
        .instr_req_o         ( mem_ireq_o    ),
        .instr_gnt_i         ( mem_ignt_i    ),
        .instr_rvalid_i      ( mem_irvalid_i ),
        .instr_addr_o        ( mem_iaddr_o   ),
        .instr_memtype_o     (               ),
        .instr_prot_o        (               ),
        .instr_dbg_o         (               ),
        .instr_rdata_i       ( mem_irdata_i  ),
        .instr_err_i         ( mem_ierr_i    ),
        .data_req_o          ( mem_req_o     ),
        .data_gnt_i          ( mem_gnt_i     ),     //TODO: Might need to block here for pending vector memory ops
        .data_rvalid_i       ( mem_rvalid_i | mem_wvalid_i ),
        .data_addr_o         ( mem_addr_o    ),
        .data_be_o           ( mem_be_o      ),
        .data_we_o           ( mem_we_o      ),
        .data_wdata_o        ( mem_wdata_o   ),
        .data_memtype_o      (               ),
        .data_prot_o         (               ),
        .data_dbg_o          (               ),
        .data_atop_o         (               ),
        .data_rdata_i        ( mem_rdata_i   ),
        .data_err_i          ( mem_err_i     ),
        .data_exokay_i       ( 1'b0          ),
        .mcycle_o            (               ),
        //Necessary XIF Ports
        .xif_issue_if        ( host_xif      ),
        .xif_commit_if       ( host_xif      ),
        .xif_result_if       ( host_xif      ),
        //Additional XIF Ports
        .xif_compressed_if   ( host_xif      ),
        .xif_mem_if          ( host_xif      ),
        .xif_mem_result_if   ( host_xif      ),

        .irq_i               ( '0            ),
        .clic_irq_i          ( '0            ),
        .clic_irq_id_i       ( '0            ),
        .clic_irq_level_i    ( '0            ),
        .clic_irq_priv_i     ( '0            ),
        .clic_irq_shv_i      ( '0            ),
        .fencei_flush_req_o  (               ),
        .fencei_flush_ack_i  ( 1'b0          ),
        .debug_req_i         ( 1'b0          ),
        .debug_havereset_o   (               ),
        .debug_running_o     (               ),
        .debug_halted_o      (               ),
        .fetch_enable_i      ( 1'b1          ),
        .core_sleep_o        (               )
    );

    ///////////////////////////////////////////////////////////////////////////
    // VECTOR CORE INTEGRATION

    vproc_core #(
        .XIF_ID_W           ( X_ID_WIDTH         ),
        .XIF_MEM_W          ( VMEM_W             ),
        .VREG_TYPE          ( VREG_TYPE          ),
        .MUL_TYPE           ( MUL_TYPE           ),
        .VLSU_FLAGS         ( VLSU_FLAGS         ),
        .BUF_FLAGS          ( BUF_FLAGS          ),
        .OBI_CFG            ( OBI_CFG            ),
        .PORT_QUEUE_DEPTH   ( PORT_QUEUE_DEPTH   ),
        .MEM_PORTS          ( MEM_PORTS          ),
        .DONT_CARE_ZERO     ( 1'b0               ),
        .ASYNC_RESET        ( 1'b0               )
    ) v_core (
        .clk_i              ( clk_i              ),
        .rst_ni             ( rst_ni             ),

        .xif_issue_if       ( vcore_xif          ),
        .xif_commit_if      ( vcore_xif          ),
        .xif_result_if      ( vcore_xif          ),
        .obi_bus            ( vcore_obi_bus      ),

        .pending_load_o     ( vect_pending_load  ),
        .pending_store_o    ( vect_pending_store ),

        .csr_vtype_o        ( csr_vtype          ),
        .csr_vl_o           ( csr_vl             ),
        .csr_vlenb_o        ( csr_vlenb          ),
        .csr_vstart_o       ( csr_vstart_rd      ),
        .csr_vstart_i       ( csr_vstart_wr      ),
        .csr_vstart_set_i   ( csr_vstart_wren    ),
        .csr_vxrm_o         ( csr_vxrm_rd        ),
        .csr_vxrm_i         ( csr_vxrm_wr        ),
        .csr_vxrm_set_i     ( csr_vxrm_wren      ),
        .csr_vxsat_o        ( csr_vxsat_rd       ),
        .csr_vxsat_i        ( csr_vxsat_wr       ),
        .csr_vxsat_set_i    ( csr_vxsat_wren     ),
        // `ifdef RISCV_ZVE32F
        // TODO: Reconnect FPU_SS
        // .fpr_wr_req_valid   ( fpr_wr_req_valid   ),
        // .fpr_wr_req_addr_o  ( fpr_wr_req_addr    ),
        // .fpr_res_valid      ( fpr_wr_resp_valid  ),
        // .float_round_mode_i ( float_round_mode   ),

        // .fpu_res_acc (fpu_ss_res_accepted),
        // .fpu_res_id (fpu_res_id),

        // `endif

        .pend_vreg_wr_map_o ( pend_vreg_wr_map_o )
    );

    ///////////////////////////////////////////////////////////////////////////
    // CMO COPROCESSOR AND XIF MUX

    logic        cmo_issue_ready, cmo_accept, cmo_writeback, cmo_dualwrite, cmo_loadstore, cmo_exc;
    logic [2:0]  cmo_dualread;
    logic        cmo_commit_valid;
    logic        cmo_result_valid, cmo_result_ready;
    logic [X_ID_WIDTH-1:0] cmo_result_id;
    logic [31:0] cmo_result_data;
    logic [4:0]  cmo_result_rd;
    logic        cmo_result_we, cmo_result_exc, cmo_result_err, cmo_result_dbg;
    logic [5:0]  cmo_result_exccode;
    logic        issue_sel_cmo, result_sel_cmo;

    // Vicuna reports a store as done before its last writes have left. A cbo.*
    // (MISC-MEM opcode) must wait for them, a prefetch does not have to.
    logic        cmo_hold;
    assign cmo_hold = (host_xif.issue_req.instr[6:0] == 7'h0f) & vect_pending_store;

    cmo_integration_top i_cmo (
        .clk_i               ( clk_i                          ),
        .rst_ni              ( rst_ni                         ),

        .issue_valid_i       ( host_xif.issue_valid           ),
        .issue_instr_i       ( host_xif.issue_req.instr       ),
        .issue_mode_i        ( host_xif.issue_req.mode        ),
        .issue_id_i          ( host_xif.issue_req.id          ),
        .issue_rs1_i         ( host_xif.issue_req.rs[0]       ),
        .issue_rs1_valid_i   ( host_xif.issue_req.rs_valid[0] & ~cmo_hold ),
        .issue_ready_o       ( cmo_issue_ready                ),
        .issue_accept_o      ( cmo_accept                     ),
        .issue_writeback_o   ( cmo_writeback                  ),
        .issue_dualwrite_o   ( cmo_dualwrite                  ),
        .issue_dualread_o    ( cmo_dualread                   ),
        .issue_loadstore_o   ( cmo_loadstore                  ),
        .issue_exc_o         ( cmo_exc                        ),

        .commit_valid_i      ( cmo_commit_valid               ),
        .commit_id_i         ( host_xif.commit.id             ),
        .commit_kill_i       ( host_xif.commit.commit_kill    ),

        .result_ready_i      ( cmo_result_ready               ),
        .result_valid_o      ( cmo_result_valid               ),
        .result_id_o         ( cmo_result_id                  ),
        .result_data_o       ( cmo_result_data                ),
        .result_rd_o         ( cmo_result_rd                  ),
        .result_we_o         ( cmo_result_we                  ),
        .result_exc_o        ( cmo_result_exc                 ),
        .result_exccode_o    ( cmo_result_exccode             ),
        .result_error_o      ( cmo_result_err                 ),
        .result_dbg_o        ( cmo_result_dbg                 ),

        .cmo_req_id_o        (                                ),
        .cmo_req_mode_o      (                                ),

        .cache_req_valid_o   ( cache_req_valid_o              ),
        .cache_req_ready_i   ( cache_req_ready_i              ),
        .cache_req_addr_o    ( cache_req_addr_o               ),
        .cache_req_op_o      ( cache_req_op_o                 ),
        .cache_rsp_valid_i   ( cache_rsp_valid_i              ),
        .cache_rsp_exc_i     ( 1'b0                           ),
        .cache_rsp_exccode_i ( '0                             ),
        .cache_rsp_error_i   ( 1'b0                           )
    );

    xif_mux #(
        .ID_W                ( X_ID_WIDTH                     )
    ) i_xif_mux (
        .clk_i               ( clk_i                          ),
        .rst_ni              ( rst_ni                         ),

        .issue_valid_i       ( host_xif.issue_valid           ),
        .issue_id_i          ( host_xif.issue_req.id          ),
        .issue_ready_o       ( host_xif.issue_ready           ),
        .issue_sel_cmo_o     ( issue_sel_cmo                  ),
        .cmo_issue_ready_i   ( cmo_issue_ready                ),
        .cmo_issue_accept_i  ( cmo_accept                     ),
        .vec_issue_valid_o   ( vcore_xif.issue_valid          ),
        .vec_issue_ready_i   ( vcore_xif.issue_ready          ),

        .commit_valid_i      ( host_xif.commit_valid          ),
        .commit_id_i         ( host_xif.commit.id             ),
        .commit_kill_i       ( host_xif.commit.commit_kill    ),
        .cmo_commit_valid_o  ( cmo_commit_valid               ),
        .vec_commit_valid_o  ( vcore_xif.commit_valid         ),

        .result_valid_o      ( host_xif.result_valid          ),
        .result_ready_i      ( host_xif.result_ready          ),
        .result_sel_cmo_o    ( result_sel_cmo                 ),
        .cmo_result_valid_i  ( cmo_result_valid               ),
        .cmo_result_ready_o  ( cmo_result_ready               ),
        .vec_result_valid_i  ( vcore_xif.result_valid         ),
        .vec_result_ready_o  ( vcore_xif.result_ready         )
    );

    assign vcore_xif.issue_req.instr     = host_xif.issue_req.instr;
    assign vcore_xif.issue_req.mode      = host_xif.issue_req.mode;
    assign vcore_xif.issue_req.id        = host_xif.issue_req.id;
    assign vcore_xif.issue_req.rs        = host_xif.issue_req.rs;
    assign vcore_xif.issue_req.rs_valid  = host_xif.issue_req.rs_valid;
    assign vcore_xif.commit.id           = host_xif.commit.id;
    assign vcore_xif.commit.commit_kill  = host_xif.commit.commit_kill;

    assign host_xif.issue_resp.accept    = issue_sel_cmo ? cmo_accept    : vcore_xif.issue_resp.accept;
    assign host_xif.issue_resp.writeback = issue_sel_cmo ? cmo_writeback : vcore_xif.issue_resp.writeback;
    assign host_xif.issue_resp.dualwrite = issue_sel_cmo ? cmo_dualwrite : vcore_xif.issue_resp.dualwrite;
    assign host_xif.issue_resp.dualread  = issue_sel_cmo ? cmo_dualread  : vcore_xif.issue_resp.dualread;
    assign host_xif.issue_resp.loadstore = issue_sel_cmo ? cmo_loadstore : vcore_xif.issue_resp.loadstore;
    assign host_xif.issue_resp.exc       = issue_sel_cmo ? cmo_exc       : vcore_xif.issue_resp.exc;

    assign host_xif.result.id      = result_sel_cmo ? cmo_result_id      : vcore_xif.result.id;
    assign host_xif.result.data    = result_sel_cmo ? cmo_result_data    : vcore_xif.result.data;
    assign host_xif.result.rd      = result_sel_cmo ? cmo_result_rd      : vcore_xif.result.rd;
    assign host_xif.result.we      = result_sel_cmo ? cmo_result_we      : vcore_xif.result.we;
    assign host_xif.result.exc     = result_sel_cmo ? cmo_result_exc     : vcore_xif.result.exc;
    assign host_xif.result.exccode = result_sel_cmo ? cmo_result_exccode : vcore_xif.result.exccode;
    assign host_xif.result.err     = result_sel_cmo ? cmo_result_err     : vcore_xif.result.err;
    assign host_xif.result.dbg     = result_sel_cmo ? cmo_result_dbg     : vcore_xif.result.dbg;

    ///////////
    //Connect Vector OBI bus to vproc_top ports
    // TODO: Currently only support for a single port
    ///////////

    //OBI Request
    assign vec_mem_req_o[0]     = vcore_obi_bus[0].req;
    assign vec_mem_addr_o[0]    = vcore_obi_bus[0].addr;
    assign vec_mem_we_o [0]     = vcore_obi_bus[0].we;
    assign vec_mem_be_o [0]     = vcore_obi_bus[0].be;
    assign vec_mem_wdata_o [0]  = vcore_obi_bus[0].wdata;
    assign vec_mem_id_o [0]     = vcore_obi_bus[0].aid;
    assign vcore_obi_bus[0].gnt = vec_mem_gnt_i[0];

    //OBI Response
    assign vcore_obi_bus[0].rvalid = vec_mem_rvalid_i[0];
    assign vcore_obi_bus[0].err    = vec_mem_err_i[0];
    assign vcore_obi_bus[0].rdata  = vec_mem_rdata_i[0];
    assign vcore_obi_bus[0].rid    = vec_mem_id_i[0];


endmodule
