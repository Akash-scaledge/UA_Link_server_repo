

`ifndef UALINK_UPLI_CONFIG_SV
`define UALINK_UPLI_CONFIG_SV

class ualink_upli_config extends uvm_object;

  `uvm_object_utils(ualink_upli_config)

  // ============================================================
  // Misc Configurations
  // ============================================================

  // Configure Agent as Active or Passive
  bit is_active;

  // Configure Agent's bifurgation mode
  upli_bif_e bifurgation_mode;

  // Configure to send autmatic credits based on number of configured credits.
  bit send_credit_auto;
  // [p2p] completer answers every request it receives:
  //       Read/AtomicR -> read response with data, others -> write response
  bit auto_response = 0;
  // [credit-ret] give a credit back for every beat received: Request/OrigData on a
  //              completer, WrRsp/RdRsp on an originator. 0 = initial credits only.
  bit credit_return = 1;
  // [credit-stall] completer: while 1, the credits of received Requests / OrigData
  //                beats are kept, as if the buffers were still full. Back to 0:
  //                all of them are given back. May change at any time; the initial
  //                credits are not affected.
  bit hold_req_credits       = 0;
  bit hold_orig_data_credits = 0;
  // [credit-init] a sender waits, per port and channel, until *CreditInitDone was high
  //               for credit_init_done_cycles clocks in a row (spec 2.6: more than 1).
  //               wait_credit_init_done = 0 sends as soon as a credit arrives (NOT
  //               allowed by the spec; only for negative tests).
  bit wait_credit_init_done = 1;
  int unsigned credit_init_done_cycles = 2;
  // [parity] check the parity of everything this agent receives (spec 2.7, 3.1).
  //          0 = off, e.g. for a peer that does not drive parity.
  bit parity_check = 1;
  // [parity] a UPLI Control Error puts this agent in Drop Mode until reset (spec
  //          3.1.3). 0 = the error is only reported and the beat is still used.
  bit parity_drop_mode = 1;
  // [parity] error injection, sender side: n = invert this parity signal on the n-th
  //          beat (or credit release) sent from now on, once. 0 = no injection.
  int unsigned parity_err_inj[UPLI_PAR_NUM];
  // [spec-fix] 1 = Authorization is active: this agent drives the AuthTag of the
  //            transaction. 0 = it drives ReqAuthTag / WrRspAuthTag / RdRspAuthTag
  //            as 0 (spec tables 2-2, 2-8, 2-11).
  bit auth_active = 0;
  // [mem-model] byte-addressed memory behind this completer. With auto_response
  //             = 1, Writes are stored here and Reads are answered from here.
  //             Tests / scoreboards can peek: cfg.mem.read_byte(addr, written)
  ualink_upli_mem_model mem;

  // [spec-fix] Initial credits per channel, [port] for Pool and [port][vc] for VC
  //            credits. Both kinds are released, on every port of bifurgation_mode;
  //            0 = none of that kind. set_pool_credits() sets all ports at once.
  // Maximum number of Request credit to send by Completer to Originator
  int unsigned max_number_of_pool_request_cmd_credit[2**`UPLI_MAX_REQ_PORT_ID_WIDTH];

  // Maximum number of Request credit to send by Completer to Originator
  int unsigned max_number_of_vc_request_cmd_credit[(2**`UPLI_MAX_REQ_PORT_ID_WIDTH)-1:0][(2**`UPLI_MAX_REQ_VC_WIDTH)-1:0];

  // Maximum number of Orignator Data credit to send by Completer to Originator
  int unsigned max_number_of_pool_orig_data_credit[(2**`UPLI_MAX_REQ_PORT_ID_WIDTH)-1:0];

  // Maximum number of Orignator Data credit to send by Completer to Originator
  int unsigned max_number_of_vc_orig_data_credit[(2**`UPLI_MAX_REQ_PORT_ID_WIDTH)-1:0][(2**`UPLI_MAX_REQ_VC_WIDTH)-1:0];

  // Maximum number of Write response credit to send by Originator to Completer.
  int unsigned max_number_of_pool_wr_rsp_credit[(2**`UPLI_MAX_REQ_PORT_ID_WIDTH)-1:0];

  // Maximum number of Write response credit to send by Originator to Completer.
  int unsigned max_number_of_vc_wr_rsp_credit[(2**`UPLI_MAX_REQ_PORT_ID_WIDTH)-1:0][(2**`UPLI_MAX_REQ_VC_WIDTH)-1:0];

  // Maximum number of Read response credit to send by Originator to Completer.
  int unsigned max_number_of_pool_rd_rsp_credit[(2**`UPLI_MAX_REQ_PORT_ID_WIDTH)-1:0];

  // Maximum number of Read response credit to send by Originator to Completer.
  int unsigned max_number_of_vc_rd_rsp_credit[(2**`UPLI_MAX_REQ_PORT_ID_WIDTH)-1:0][(2**`UPLI_MAX_REQ_VC_WIDTH)-1:0];

  // [acc-id] accelerator IDs of the requests an originator sends: ReqSrcPhysAccID and
  //          ReqDstPhysAccID. -1 = as in the transaction. ualink_system_config sets them.
  int req_src_acc_id = -1;
  int req_dst_acc_id = -1;

  // [ports] number of this station in its accelerator
  int unsigned station_id = 0;

  // Number of VC per port enabled
  int num_of_vc;

  // ============================================================
  // Request Channel Widths
  // ============================================================
  int unsigned req_port_id_width          = `UPLI_MAX_REQ_PORT_ID_WIDTH;
  int unsigned req_asi_width              = `UPLI_MAX_REQ_ASI_WIDTH;
  int unsigned req_auth_tag_width         = `UPLI_MAX_REQ_AUTH_TAG_WIDTH;
  int unsigned req_src_phys_acc_id_width  = `UPLI_MAX_REQ_SRC_PHYS_ACC_ID_WIDTH;
  int unsigned req_dst_phys_acc_id_width  = `UPLI_MAX_REQ_DST_PHYS_ACC_ID_WIDTH;
  int unsigned req_tag_width              = `UPLI_MAX_REQ_TAG_WIDTH;
  int unsigned req_num_beats_width        = `UPLI_MAX_REQ_NUM_BEATS_WIDTH;
  int unsigned req_addr_width             = `UPLI_MAX_REQ_ADDR_WIDTH;
  int unsigned req_cmd_width              = `UPLI_MAX_REQ_CMD_WIDTH;
  int unsigned req_len_width              = `UPLI_MAX_REQ_LEN_WIDTH;
  int unsigned req_attr_width             = `UPLI_MAX_REQ_ATTR_WIDTH;
  int unsigned req_meta_data_width        = `UPLI_MAX_REQ_META_DATA_WIDTH;
  int unsigned req_vc_width               = `UPLI_MAX_REQ_VC_WIDTH;

  // Request Credit
  int unsigned req_credit_init_done_width = `UPLI_MAX_REQ_CREDIT_INIT_DONE_WIDTH;
  int unsigned req_credit_vld_width       = `UPLI_MAX_REQ_CREDIT_VLD_WIDTH;
  int unsigned req_credit_pool_width      = `UPLI_MAX_REQ_CREDIT_POOL_WIDTH;
  int unsigned req_credit_port_vc_width   = `UPLI_MAX_REQ_CREDIT_PORT0_VC_WIDTH;
  int unsigned req_credit_port_num_width  = `UPLI_MAX_REQ_CREDIT_PORT0_NUM_WIDTH;

  // ============================================================
  // Originator Data Channel Widths
  // ============================================================
  int unsigned orig_data_port_id_width    = `UPLI_MAX_ORIG_DATA_PORT_ID_WIDTH;
  int unsigned orig_data_width            = `UPLI_MAX_ORIG_DATA_WIDTH;
  int unsigned orig_data_byte_en_width    = (`UPLI_MAX_ORIG_DATA_WIDTH / 8);
  int unsigned orig_data_offset_width     = `UPLI_MAX_ORIG_DATA_OFFSET_WIDTH;
  int unsigned orig_data_vc_width         = `UPLI_MAX_ORIG_DATA_VC_WIDTH;

  // Originator Credit
  int unsigned orig_credit_init_done_width = `UPLI_MAX_ORIG_DATA_CREDIT_INIT_DONE_WIDTH;
  int unsigned orig_credit_vld_width       = `UPLI_MAX_ORIG_DATA_CREDIT_VLD_WIDTH;
  int unsigned orig_credit_pool_width      = `UPLI_MAX_ORIG_DATA_CREDIT_POOL_WIDTH;
  int unsigned orig_credit_port_vc_width   = `UPLI_MAX_ORIG_DATA_CREDIT_PORT0_VC_WIDTH;
  int unsigned orig_credit_port_num_width  = `UPLI_MAX_ORIG_DATA_CREDIT_PORT0_NUM_WIDTH;

  // ============================================================
  // Write Response Channel Widths
  // ============================================================
  int unsigned wr_rsp_port_id_width       = `UPLI_MAX_WR_RSP_PORT_ID_WIDTH;
  int unsigned wr_rsp_auth_tag_width      = `UPLI_MAX_WR_RSP_AUTH_TAG_WIDTH;
  int unsigned wr_rsp_src_phys_acc_id_width = `UPLI_MAX_WR_RSP_SRC_PHYS_ACC_ID_WIDTH;
  int unsigned wr_rsp_dst_phys_acc_id_width = `UPLI_MAX_WR_RSP_DST_PHYS_ACC_ID_WIDTH;
  int unsigned wr_rsp_tag_width           = `UPLI_MAX_WR_RSP_TAG_WIDTH;
  int unsigned wr_rsp_status_width        = `UPLI_MAX_WR_RSP_STATUS_WIDTH;
  int unsigned wr_rsp_vc_width            = `UPLI_MAX_WR_RSP_VC_WIDTH;

  // Write Response Credit
  int unsigned wr_rsp_credit_init_done_width = `UPLI_MAX_WR_RSP_CREDIT_INIT_DONE_WIDTH;
  int unsigned wr_rsp_credit_vld_width       = `UPLI_MAX_WR_RSP_CREDIT_VLD_WIDTH;
  int unsigned wr_rsp_credit_pool_width      = `UPLI_MAX_WR_RSP_CREDIT_POOL_WIDTH;
  int unsigned wr_rsp_credit_port_vc_width   = `UPLI_MAX_WR_RSP_CREDIT_PORT0_VC_WIDTH;
  int unsigned wr_rsp_credit_port_num_width  = `UPLI_MAX_WR_RSP_CREDIT_PORT0_NUM_WIDTH;

  // ============================================================
  // Read Response & Data Channel Widths
  // ============================================================
  int unsigned rd_rsp_port_id_width       = `UPLI_MAX_RD_RSP_PORT_ID_WIDTH;
  int unsigned rd_rsp_auth_tag_width      = `UPLI_MAX_RD_RSP_AUTH_TAG_WIDTH;
  int unsigned rd_rsp_src_phys_acc_id_width = `UPLI_MAX_RD_RSP_SRC_PHYS_ACC_ID_WIDTH;
  int unsigned rd_rsp_dst_phys_acc_id_width = `UPLI_MAX_RD_RSP_DST_PHYS_ACC_ID_WIDTH;
  int unsigned rd_rsp_tag_width           = `UPLI_MAX_RD_RSP_TAG_WIDTH;
  int unsigned rd_rsp_num_beats_width     = `UPLI_MAX_RD_RSP_NUM_BEATS_WIDTH;
  int unsigned rd_rsp_data_width          = `UPLI_MAX_RD_RSP_DATA_WIDTH;
  int unsigned rd_rsp_status_width        = `UPLI_MAX_RD_RSP_STATUS_WIDTH;
  int unsigned rd_rsp_offset_width        = `UPLI_MAX_RD_RSP_OFFSET_WIDTH;
  int unsigned rd_rsp_vc_width            = `UPLI_MAX_RD_RSP_VC_WIDTH;

  // Read Response Credit
  int unsigned rd_rsp_credit_init_done_width = `UPLI_MAX_RD_RSP_CREDIT_INIT_DONE_WIDTH;
  int unsigned rd_rsp_credit_vld_width       = `UPLI_MAX_RD_RSP_CREDIT_VLD_WIDTH;
  int unsigned rd_rsp_credit_pool_width      = `UPLI_MAX_RD_RSP_CREDIT_POOL_WIDTH;
  int unsigned rd_rsp_credit_port_vc_width   = `UPLI_MAX_RD_RSP_CREDIT_PORT0_VC_WIDTH;
  int unsigned rd_rsp_credit_port_num_width  = `UPLI_MAX_RD_RSP_CREDIT_PORT0_NUM_WIDTH;

  // Reset 
  int unsigned num_clk_after_reset_assert;

  function new(string name = "ualink_upli_config");
    super.new(name);
    mem = ualink_upli_mem_model::type_id::create({name, "_mem"});   // [mem-model]
  endfunction

  // [ports] ports of the station, 4, 2 or 1. They share the UPLI channels in turns (spec 2.5).
  virtual function int unsigned num_ports();
    case (bifurgation_mode)
      UPLI_BIF_X1_4: return 4;
      UPLI_BIF_X2_2: return 2;
      default:       return 1;
    endcase
  endfunction

  // [ports] *CreditInitDone with all ports of the station high
  virtual function bit [3:0] port_mask();
    return 4'b1111 >> (4 - num_ports());
  endfunction

  // [ports] the same Pool credits on every port: Request and OrigData for a completer,
  //         WrRsp and RdRsp for an originator
  virtual function void set_pool_credits(int unsigned req, int unsigned orig_data,
                                         int unsigned wr_rsp, int unsigned rd_rsp);
    for (int p = 0; p < 2**`UPLI_MAX_REQ_PORT_ID_WIDTH; p++) begin
      max_number_of_pool_request_cmd_credit[p] = req;
      max_number_of_pool_orig_data_credit[p]   = orig_data;
      max_number_of_pool_wr_rsp_credit[p]      = wr_rsp;
      max_number_of_pool_rd_rsp_credit[p]      = rd_rsp;
    end
  endfunction

  extern function void do_copy(uvm_object rhs);
  extern function string convert2string();
  extern function bit is_valid();

endclass: ualink_upli_config

// ============================================================
// do_copy
// ============================================================
function void ualink_upli_config::do_copy(uvm_object rhs);
  ualink_upli_config cfg_rhs;

  if (!$cast(cfg_rhs, rhs)) begin
    `uvm_fatal(get_type_name(),
      "do_copy: rhs is not of type ualink_upli_config")
  end

  // Misc
  is_active = cfg_rhs.is_active;
  bifurgation_mode = cfg_rhs.bifurgation_mode;
  send_credit_auto = cfg_rhs.send_credit_auto;
  wait_credit_init_done = cfg_rhs.wait_credit_init_done;       // [credit-init]
  credit_init_done_cycles = cfg_rhs.credit_init_done_cycles;
  parity_check = cfg_rhs.parity_check;                         // [parity]
  parity_drop_mode = cfg_rhs.parity_drop_mode;
  parity_err_inj = cfg_rhs.parity_err_inj;
  auth_active = cfg_rhs.auth_active;                           // [spec-fix]
  req_src_acc_id = cfg_rhs.req_src_acc_id;                     // [acc-id]
  req_dst_acc_id = cfg_rhs.req_dst_acc_id;
  station_id = cfg_rhs.station_id;                             // [ports]
  max_number_of_pool_request_cmd_credit = cfg_rhs.max_number_of_pool_request_cmd_credit;
  max_number_of_pool_orig_data_credit = cfg_rhs.max_number_of_pool_orig_data_credit;
  max_number_of_pool_wr_rsp_credit = cfg_rhs.max_number_of_pool_wr_rsp_credit;
  max_number_of_pool_rd_rsp_credit = cfg_rhs.max_number_of_pool_rd_rsp_credit;
  max_number_of_vc_request_cmd_credit = cfg_rhs.max_number_of_vc_request_cmd_credit;
  max_number_of_vc_orig_data_credit = cfg_rhs.max_number_of_vc_orig_data_credit;
  max_number_of_vc_wr_rsp_credit = cfg_rhs.max_number_of_vc_wr_rsp_credit;
  max_number_of_vc_rd_rsp_credit = cfg_rhs.max_number_of_vc_rd_rsp_credit;

  // -------- Request
  req_port_id_width          = cfg_rhs.req_port_id_width;
  req_asi_width              = cfg_rhs.req_asi_width;
  req_auth_tag_width         = cfg_rhs.req_auth_tag_width;
  req_src_phys_acc_id_width  = cfg_rhs.req_src_phys_acc_id_width;
  req_dst_phys_acc_id_width  = cfg_rhs.req_dst_phys_acc_id_width;
  req_tag_width              = cfg_rhs.req_tag_width;
  req_num_beats_width        = cfg_rhs.req_num_beats_width;
  req_addr_width             = cfg_rhs.req_addr_width;
  req_cmd_width              = cfg_rhs.req_cmd_width;
  req_len_width              = cfg_rhs.req_len_width;
  req_attr_width             = cfg_rhs.req_attr_width;
  req_meta_data_width        = cfg_rhs.req_meta_data_width;
  req_vc_width               = cfg_rhs.req_vc_width;
  req_credit_init_done_width = cfg_rhs.req_credit_init_done_width;
  req_credit_vld_width       = cfg_rhs.req_credit_vld_width;
  req_credit_pool_width      = cfg_rhs.req_credit_pool_width;
  req_credit_port_vc_width   = cfg_rhs.req_credit_port_vc_width;
  req_credit_port_num_width  = cfg_rhs.req_credit_port_num_width;

  // -------- Originator
  orig_data_port_id_width    = cfg_rhs.orig_data_port_id_width;
  orig_data_width            = cfg_rhs.orig_data_width;
  orig_data_byte_en_width    = cfg_rhs.orig_data_byte_en_width;
  orig_data_offset_width     = cfg_rhs.orig_data_offset_width;
  orig_data_vc_width         = cfg_rhs.orig_data_vc_width;
  orig_credit_init_done_width = cfg_rhs.orig_credit_init_done_width;
  orig_credit_vld_width       = cfg_rhs.orig_credit_vld_width;
  orig_credit_pool_width      = cfg_rhs.orig_credit_pool_width;
  orig_credit_port_vc_width   = cfg_rhs.orig_credit_port_vc_width;
  orig_credit_port_num_width  = cfg_rhs.orig_credit_port_num_width;

  // -------- Write Response
  wr_rsp_port_id_width       = cfg_rhs.wr_rsp_port_id_width;
  wr_rsp_auth_tag_width      = cfg_rhs.wr_rsp_auth_tag_width;
  wr_rsp_src_phys_acc_id_width = cfg_rhs.wr_rsp_src_phys_acc_id_width;
  wr_rsp_dst_phys_acc_id_width = cfg_rhs.wr_rsp_dst_phys_acc_id_width;
  wr_rsp_tag_width           = cfg_rhs.wr_rsp_tag_width;
  wr_rsp_status_width        = cfg_rhs.wr_rsp_status_width;
  wr_rsp_vc_width            = cfg_rhs.wr_rsp_vc_width;
  wr_rsp_credit_init_done_width = cfg_rhs.wr_rsp_credit_init_done_width;
  wr_rsp_credit_vld_width       = cfg_rhs.wr_rsp_credit_vld_width;
  wr_rsp_credit_pool_width      = cfg_rhs.wr_rsp_credit_pool_width;
  wr_rsp_credit_port_vc_width   = cfg_rhs.wr_rsp_credit_port_vc_width;
  wr_rsp_credit_port_num_width  = cfg_rhs.wr_rsp_credit_port_num_width;

  // -------- Read Response
  rd_rsp_port_id_width       = cfg_rhs.rd_rsp_port_id_width;
  rd_rsp_auth_tag_width      = cfg_rhs.rd_rsp_auth_tag_width;
  rd_rsp_src_phys_acc_id_width = cfg_rhs.rd_rsp_src_phys_acc_id_width;
  rd_rsp_dst_phys_acc_id_width = cfg_rhs.rd_rsp_dst_phys_acc_id_width;
  rd_rsp_tag_width           = cfg_rhs.rd_rsp_tag_width;
  rd_rsp_num_beats_width     = cfg_rhs.rd_rsp_num_beats_width;
  rd_rsp_data_width          = cfg_rhs.rd_rsp_data_width;
  rd_rsp_status_width        = cfg_rhs.rd_rsp_status_width;
  rd_rsp_offset_width        = cfg_rhs.rd_rsp_offset_width;
  rd_rsp_vc_width            = cfg_rhs.rd_rsp_vc_width;
  rd_rsp_credit_init_done_width = cfg_rhs.rd_rsp_credit_init_done_width;
  rd_rsp_credit_vld_width       = cfg_rhs.rd_rsp_credit_vld_width;
  rd_rsp_credit_pool_width      = cfg_rhs.rd_rsp_credit_pool_width;
  rd_rsp_credit_port_vc_width   = cfg_rhs.rd_rsp_credit_port_vc_width;
  rd_rsp_credit_port_num_width  = cfg_rhs.rd_rsp_credit_port_num_width;

  num_clk_after_reset_assert    = cfg_rhs.num_clk_after_reset_assert;

endfunction

function string ualink_upli_config::convert2string();
  string s;

  s = "\n============================================================\n";
  s = {s, "        U A L I N K   C O N F I G : ",
           get_full_name(), "\n"};
  s = {s, "============================================================\n"};

  s = {s, $sformatf("| is_active                    | %d |\n", is_active)};
  s = {s, $sformatf("| bifurgation_mode             | %s |\n", bifurgation_mode.name())};
  // ============================================================
  // Request Channel
  // ============================================================
  s = {s, "\n[ REQUEST CHANNEL WIDTHS ]\n"};
  s = {s, "+--------------------------------------+-------+\n"};
  s = {s, "| Field                                | Width |\n"};
  s = {s, "+--------------------------------------+-------+\n"};
  s = {s, $sformatf("| req_port_id_width                    | %5d |\n", req_port_id_width)};
  s = {s, $sformatf("| req_asi_width                        | %5d |\n", req_asi_width)};
  s = {s, $sformatf("| req_auth_tag_width                   | %5d |\n", req_auth_tag_width)};
  s = {s, $sformatf("| req_src_phys_acc_id_width            | %5d |\n", req_src_phys_acc_id_width)};
  s = {s, $sformatf("| req_dst_phys_acc_id_width            | %5d |\n", req_dst_phys_acc_id_width)};
  s = {s, $sformatf("| req_tag_width                        | %5d |\n", req_tag_width)};
  s = {s, $sformatf("| req_num_beats_width                  | %5d |\n", req_num_beats_width)};
  s = {s, $sformatf("| req_addr_width                       | %5d |\n", req_addr_width)};
  s = {s, $sformatf("| req_cmd_width                        | %5d |\n", req_cmd_width)};
  s = {s, $sformatf("| req_len_width                        | %5d |\n", req_len_width)};
  s = {s, $sformatf("| req_attr_width                       | %5d |\n", req_attr_width)};
  s = {s, $sformatf("| req_meta_data_width                  | %5d |\n", req_meta_data_width)};
  s = {s, $sformatf("| req_vc_width                         | %5d |\n", req_vc_width)};
  s = {s, $sformatf("| req_credit_init_done_width           | %5d |\n", req_credit_init_done_width)};
  s = {s, $sformatf("| req_credit_vld_width                 | %5d |\n", req_credit_vld_width)};
  s = {s, $sformatf("| req_credit_pool_width                | %5d |\n", req_credit_pool_width)};
  s = {s, $sformatf("| req_credit_port_vc_width             | %5d |\n", req_credit_port_vc_width)};
  s = {s, $sformatf("| req_credit_port_num_width            | %5d |\n", req_credit_port_num_width)};
  s = {s, "+--------------------------------------+-------+\n"};

  // ============================================================
  // Originator Data Channel
  // ============================================================
  s = {s, "\n[ ORIGINATOR DATA CHANNEL WIDTHS ]\n"};
  s = {s, "+--------------------------------------+-------+\n"};
  s = {s, "| Field                                | Width |\n"};
  s = {s, "+--------------------------------------+-------+\n"};
  s = {s, $sformatf("| orig_data_port_id_width              | %5d |\n", orig_data_port_id_width)};
  s = {s, $sformatf("| orig_data_width                      | %5d |\n", orig_data_width)};
  s = {s, $sformatf("| orig_data_byte_en_width              | %5d |\n", orig_data_byte_en_width)};
  s = {s, $sformatf("| orig_data_offset_width               | %5d |\n", orig_data_offset_width)};
  s = {s, $sformatf("| orig_data_vc_width                   | %5d |\n", orig_data_vc_width)};
  s = {s, $sformatf("| orig_credit_init_done_width          | %5d |\n", orig_credit_init_done_width)};
  s = {s, $sformatf("| orig_credit_vld_width                | %5d |\n", orig_credit_vld_width)};
  s = {s, $sformatf("| orig_credit_pool_width               | %5d |\n", orig_credit_pool_width)};
  s = {s, $sformatf("| orig_credit_port_vc_width            | %5d |\n", orig_credit_port_vc_width)};
  s = {s, $sformatf("| orig_credit_port_num_width           | %5d |\n", orig_credit_port_num_width)};
  s = {s, "+--------------------------------------+-------+\n"};

  // ============================================================
  // Write Response Channel
  // ============================================================
  s = {s, "\n[ WRITE RESPONSE CHANNEL WIDTHS ]\n"};
  s = {s, "+--------------------------------------+-------+\n"};
  s = {s, "| Field                                | Width |\n"};
  s = {s, "+--------------------------------------+-------+\n"};
  s = {s, $sformatf("| wr_rsp_port_id_width                 | %5d |\n", wr_rsp_port_id_width)};
  s = {s, $sformatf("| wr_rsp_auth_tag_width                | %5d |\n", wr_rsp_auth_tag_width)};
  s = {s, $sformatf("| wr_rsp_src_phys_acc_id_width         | %5d |\n", wr_rsp_src_phys_acc_id_width)};
  s = {s, $sformatf("| wr_rsp_dst_phys_acc_id_width         | %5d |\n", wr_rsp_dst_phys_acc_id_width)};
  s = {s, $sformatf("| wr_rsp_tag_width                     | %5d |\n", wr_rsp_tag_width)};
  s = {s, $sformatf("| wr_rsp_status_width                  | %5d |\n", wr_rsp_status_width)};
  s = {s, $sformatf("| wr_rsp_vc_width                      | %5d |\n", wr_rsp_vc_width)};
  s = {s, $sformatf("| wr_rsp_credit_init_done_width        | %5d |\n", wr_rsp_credit_init_done_width)};
  s = {s, $sformatf("| wr_rsp_credit_vld_width              | %5d |\n", wr_rsp_credit_vld_width)};
  s = {s, $sformatf("| wr_rsp_credit_pool_width             | %5d |\n", wr_rsp_credit_pool_width)};
  s = {s, $sformatf("| wr_rsp_credit_port_vc_width          | %5d |\n", wr_rsp_credit_port_vc_width)};
  s = {s, $sformatf("| wr_rsp_credit_port_num_width         | %5d |\n", wr_rsp_credit_port_num_width)};
  s = {s, "+--------------------------------------+-------+\n"};

  // ============================================================
  // Read Response & Data Channel
  // ============================================================
  s = {s, "\n[ READ RESPONSE & DATA CHANNEL WIDTHS ]\n"};
  s = {s, "+--------------------------------------+-------+\n"};
  s = {s, "| Field                                | Width |\n"};
  s = {s, "+--------------------------------------+-------+\n"};
  s = {s, $sformatf("| rd_rsp_port_id_width                 | %5d |\n", rd_rsp_port_id_width)};
  s = {s, $sformatf("| rd_rsp_auth_tag_width                | %5d |\n", rd_rsp_auth_tag_width)};
  s = {s, $sformatf("| rd_rsp_src_phys_acc_id_width         | %5d |\n", rd_rsp_src_phys_acc_id_width)};
  s = {s, $sformatf("| rd_rsp_dst_phys_acc_id_width         | %5d |\n", rd_rsp_dst_phys_acc_id_width)};
  s = {s, $sformatf("| rd_rsp_tag_width                     | %5d |\n", rd_rsp_tag_width)};
  s = {s, $sformatf("| rd_rsp_num_beats_width               | %5d |\n", rd_rsp_num_beats_width)};
  s = {s, $sformatf("| rd_rsp_data_width                    | %5d |\n", rd_rsp_data_width)};
  s = {s, $sformatf("| rd_rsp_status_width                  | %5d |\n", rd_rsp_status_width)};
  s = {s, $sformatf("| rd_rsp_offset_width                  | %5d |\n", rd_rsp_offset_width)};
  s = {s, $sformatf("| rd_rsp_vc_width                      | %5d |\n", rd_rsp_vc_width)};
  s = {s, $sformatf("| rd_rsp_credit_init_done_width        | %5d |\n", rd_rsp_credit_init_done_width)};
  s = {s, $sformatf("| rd_rsp_credit_vld_width              | %5d |\n", rd_rsp_credit_vld_width)};
  s = {s, $sformatf("| rd_rsp_credit_pool_width             | %5d |\n", rd_rsp_credit_pool_width)};
  s = {s, $sformatf("| rd_rsp_credit_port_vc_width          | %5d |\n", rd_rsp_credit_port_vc_width)};
  s = {s, $sformatf("| rd_rsp_credit_port_num_width         | %5d |\n", rd_rsp_credit_port_num_width)};
  s = {s, $sformatf("| num_clk_after_reset_assert           | %5d |\n", num_clk_after_reset_assert)};
  s = {s, "+--------------------------------------+-------+\n"};

  return s;
endfunction: convert2string

function bit ualink_upli_config::is_valid();

  // [credit-init] spec 2.6: "a number of cycles greater than 1"
  if (wait_credit_init_done && (credit_init_done_cycles < 2)) begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("credit_init_done_cycles=%0d, must be 2 or more (spec 2.6)", credit_init_done_cycles));
    return 0;
  end

  // ============================================================
  // Request Channel
  // ============================================================
  if (req_port_id_width > `UPLI_MAX_REQ_PORT_ID_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("req_port_id_width=%0d > UPLI_MAX_REQ_PORT_ID_WIDTH=%0d",
                         req_port_id_width, `UPLI_MAX_REQ_PORT_ID_WIDTH));
    return 0;
  end

  if (req_asi_width > `UPLI_MAX_REQ_ASI_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("req_asi_width=%0d > UPLI_MAX_REQ_ASI_WIDTH=%0d",
                         req_asi_width, `UPLI_MAX_REQ_ASI_WIDTH));
    return 0;
  end

  if (req_auth_tag_width > `UPLI_MAX_REQ_AUTH_TAG_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("req_auth_tag_width=%0d > UPLI_MAX_REQ_AUTH_TAG_WIDTH=%0d",
                         req_auth_tag_width, `UPLI_MAX_REQ_AUTH_TAG_WIDTH));
    return 0;
  end

  if (req_src_phys_acc_id_width > `UPLI_MAX_REQ_SRC_PHYS_ACC_ID_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("req_src_phys_acc_id_width=%0d > UPLI_MAX_REQ_SRC_PHYS_ACC_ID_WIDTH=%0d",
                         req_src_phys_acc_id_width, `UPLI_MAX_REQ_SRC_PHYS_ACC_ID_WIDTH));
    return 0;
  end

  if (req_dst_phys_acc_id_width > `UPLI_MAX_REQ_DST_PHYS_ACC_ID_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("req_dst_phys_acc_id_width=%0d > UPLI_MAX_REQ_DST_PHYS_ACC_ID_WIDTH=%0d",
                         req_dst_phys_acc_id_width, `UPLI_MAX_REQ_DST_PHYS_ACC_ID_WIDTH));
    return 0;
  end

  if (req_tag_width > `UPLI_MAX_REQ_TAG_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("req_tag_width=%0d > UPLI_MAX_REQ_TAG_WIDTH=%0d",
                         req_tag_width, `UPLI_MAX_REQ_TAG_WIDTH));
    return 0;
  end

  if (req_num_beats_width > `UPLI_MAX_REQ_NUM_BEATS_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("req_num_beats_width=%0d > UPLI_MAX_REQ_NUM_BEATS_WIDTH=%0d",
                         req_num_beats_width, `UPLI_MAX_REQ_NUM_BEATS_WIDTH));
    return 0;
  end

  if (req_addr_width > `UPLI_MAX_REQ_ADDR_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("req_addr_width=%0d > UPLI_MAX_REQ_ADDR_WIDTH=%0d",
                         req_addr_width, `UPLI_MAX_REQ_ADDR_WIDTH));
    return 0;
  end

  if (req_cmd_width > `UPLI_MAX_REQ_CMD_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("req_cmd_width=%0d > UPLI_MAX_REQ_CMD_WIDTH=%0d",
                         req_cmd_width, `UPLI_MAX_REQ_CMD_WIDTH));
    return 0;
  end

  if (req_len_width > `UPLI_MAX_REQ_LEN_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("req_len_width=%0d > UPLI_MAX_REQ_LEN_WIDTH=%0d",
                         req_len_width, `UPLI_MAX_REQ_LEN_WIDTH));
    return 0;
  end

  if (req_attr_width > `UPLI_MAX_REQ_ATTR_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("req_attr_width=%0d > UPLI_MAX_REQ_ATTR_WIDTH=%0d",
                         req_attr_width, `UPLI_MAX_REQ_ATTR_WIDTH));
    return 0;
  end

  if (req_meta_data_width > `UPLI_MAX_REQ_META_DATA_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("req_meta_data_width=%0d > UPLI_MAX_REQ_META_DATA_WIDTH=%0d",
                         req_meta_data_width, `UPLI_MAX_REQ_META_DATA_WIDTH));
    return 0;
  end

  if (req_vc_width > `UPLI_MAX_REQ_VC_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("req_vc_width=%0d > UPLI_MAX_REQ_VC_WIDTH=%0d",
                         req_vc_width, `UPLI_MAX_REQ_VC_WIDTH));
    return 0;
  end

  // ----------------------------
  // Request Credit
  // ----------------------------
  if (req_credit_init_done_width > `UPLI_MAX_REQ_CREDIT_INIT_DONE_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("req_credit_init_done_width=%0d > UPLI_MAX_REQ_CREDIT_INIT_DONE_WIDTH=%0d",
                         req_credit_init_done_width, `UPLI_MAX_REQ_CREDIT_INIT_DONE_WIDTH));
    return 0;
  end

  if (req_credit_vld_width > `UPLI_MAX_REQ_CREDIT_VLD_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("req_credit_vld_width=%0d > UPLI_MAX_REQ_CREDIT_VLD_WIDTH=%0d",
                         req_credit_vld_width, `UPLI_MAX_REQ_CREDIT_VLD_WIDTH));
    return 0;
  end

  if (req_credit_pool_width > `UPLI_MAX_REQ_CREDIT_POOL_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("req_credit_pool_width=%0d > UPLI_MAX_REQ_CREDIT_POOL_WIDTH=%0d",
                         req_credit_pool_width, `UPLI_MAX_REQ_CREDIT_POOL_WIDTH));
    return 0;
  end

  if (req_credit_port_vc_width > `UPLI_MAX_REQ_CREDIT_PORT0_VC_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("req_credit_port_vc_width=%0d > UPLI_MAX_REQ_CREDIT_PORT0_VC_WIDTH=%0d",
                         req_credit_port_vc_width, `UPLI_MAX_REQ_CREDIT_PORT0_VC_WIDTH));
    return 0;
  end

  if (req_credit_port_num_width > `UPLI_MAX_REQ_CREDIT_PORT0_NUM_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("req_credit_port_num_width=%0d > UPLI_MAX_REQ_CREDIT_PORT0_NUM_WIDTH=%0d",
                         req_credit_port_num_width, `UPLI_MAX_REQ_CREDIT_PORT0_NUM_WIDTH));
    return 0;
  end

  // ============================================================
  // Originator Data + Credit
  // ============================================================
  if (orig_data_port_id_width > `UPLI_MAX_ORIG_DATA_PORT_ID_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("orig_data_port_id_width=%0d > UPLI_MAX_ORIG_DATA_PORT_ID_WIDTH=%0d",
                         orig_data_port_id_width, `UPLI_MAX_ORIG_DATA_PORT_ID_WIDTH));
    return 0;
  end

  if (orig_data_width > `UPLI_MAX_ORIG_DATA_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("orig_data_width=%0d > UPLI_MAX_ORIG_DATA_WIDTH=%0d",
                         orig_data_width, `UPLI_MAX_ORIG_DATA_WIDTH));
    return 0;
  end

  if (orig_data_offset_width > `UPLI_MAX_ORIG_DATA_OFFSET_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("orig_data_offset_width=%0d > UPLI_MAX_ORIG_DATA_OFFSET_WIDTH=%0d",
                         orig_data_offset_width, `UPLI_MAX_ORIG_DATA_OFFSET_WIDTH));
    return 0;
  end

  if (orig_data_vc_width > `UPLI_MAX_ORIG_DATA_VC_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("orig_data_vc_width=%0d > UPLI_MAX_ORIG_DATA_VC_WIDTH=%0d",
                         orig_data_vc_width, `UPLI_MAX_ORIG_DATA_VC_WIDTH));
    return 0;
  end

  if (orig_credit_init_done_width > `UPLI_MAX_ORIG_DATA_CREDIT_INIT_DONE_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("orig_credit_init_done_width=%0d > UPLI_MAX_ORIG_DATA_CREDIT_INIT_DONE_WIDTH=%0d",
                         orig_credit_init_done_width, `UPLI_MAX_ORIG_DATA_CREDIT_INIT_DONE_WIDTH));
    return 0;
  end

  if (orig_credit_vld_width > `UPLI_MAX_ORIG_DATA_CREDIT_VLD_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("orig_credit_vld_width=%0d > UPLI_MAX_ORIG_DATA_CREDIT_VLD_WIDTH=%0d",
                         orig_credit_vld_width, `UPLI_MAX_ORIG_DATA_CREDIT_VLD_WIDTH));
    return 0;
  end

  if (orig_credit_pool_width > `UPLI_MAX_ORIG_DATA_CREDIT_POOL_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("orig_credit_pool_width=%0d > UPLI_MAX_ORIG_DATA_CREDIT_POOL_WIDTH=%0d",
                         orig_credit_pool_width, `UPLI_MAX_ORIG_DATA_CREDIT_POOL_WIDTH));
    return 0;
  end

  if (orig_credit_port_vc_width > `UPLI_MAX_ORIG_DATA_CREDIT_PORT0_VC_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("orig_credit_port_vc_width=%0d > UPLI_MAX_ORIG_DATA_CREDIT_PORT0_VC_WIDTH=%0d",
                         orig_credit_port_vc_width, `UPLI_MAX_ORIG_DATA_CREDIT_PORT0_VC_WIDTH));
    return 0;
  end

  if (orig_credit_port_num_width > `UPLI_MAX_ORIG_DATA_CREDIT_PORT0_NUM_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("orig_credit_port_num_width=%0d > UPLI_MAX_ORIG_DATA_CREDIT_PORT0_NUM_WIDTH=%0d",
                         orig_credit_port_num_width, `UPLI_MAX_ORIG_DATA_CREDIT_PORT0_NUM_WIDTH));
    return 0;
  end

  // ============================================================
  // Write Response + Credit
  // ============================================================
  if (wr_rsp_port_id_width > `UPLI_MAX_WR_RSP_PORT_ID_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("wr_rsp_port_id_width=%0d > UPLI_MAX_WR_RSP_PORT_ID_WIDTH=%0d",
                         wr_rsp_port_id_width, `UPLI_MAX_WR_RSP_PORT_ID_WIDTH));
    return 0;
  end

  if (wr_rsp_auth_tag_width > `UPLI_MAX_WR_RSP_AUTH_TAG_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("wr_rsp_auth_tag_width=%0d > UPLI_MAX_WR_RSP_AUTH_TAG_WIDTH=%0d",
                         wr_rsp_auth_tag_width, `UPLI_MAX_WR_RSP_AUTH_TAG_WIDTH));
    return 0;
  end

  if (wr_rsp_src_phys_acc_id_width > `UPLI_MAX_WR_RSP_SRC_PHYS_ACC_ID_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("wr_rsp_src_phys_acc_id_width=%0d > UPLI_MAX_WR_RSP_SRC_PHYS_ACC_ID_WIDTH=%0d",
                         wr_rsp_src_phys_acc_id_width, `UPLI_MAX_WR_RSP_SRC_PHYS_ACC_ID_WIDTH));
    return 0;
  end

  if (wr_rsp_dst_phys_acc_id_width > `UPLI_MAX_WR_RSP_DST_PHYS_ACC_ID_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("wr_rsp_dst_phys_acc_id_width=%0d > UPLI_MAX_WR_RSP_DST_PHYS_ACC_ID_WIDTH=%0d",
                         wr_rsp_dst_phys_acc_id_width, `UPLI_MAX_WR_RSP_DST_PHYS_ACC_ID_WIDTH));
    return 0;
  end

  if (wr_rsp_tag_width > `UPLI_MAX_WR_RSP_TAG_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("wr_rsp_tag_width=%0d > UPLI_MAX_WR_RSP_TAG_WIDTH=%0d",
                         wr_rsp_tag_width, `UPLI_MAX_WR_RSP_TAG_WIDTH));
    return 0;
  end

  if (wr_rsp_status_width > `UPLI_MAX_WR_RSP_STATUS_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("wr_rsp_status_width=%0d > UPLI_MAX_WR_RSP_STATUS_WIDTH=%0d",
                         wr_rsp_status_width, `UPLI_MAX_WR_RSP_STATUS_WIDTH));
    return 0;
  end

  if (wr_rsp_vc_width > `UPLI_MAX_WR_RSP_VC_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("wr_rsp_vc_width=%0d > UPLI_MAX_WR_RSP_VC_WIDTH=%0d",
                         wr_rsp_vc_width, `UPLI_MAX_WR_RSP_VC_WIDTH));
    return 0;
  end

  if (wr_rsp_credit_init_done_width > `UPLI_MAX_WR_RSP_CREDIT_INIT_DONE_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("wr_rsp_credit_init_done_width=%0d > UPLI_MAX_WR_RSP_CREDIT_INIT_DONE_WIDTH=%0d",
                         wr_rsp_credit_init_done_width, `UPLI_MAX_WR_RSP_CREDIT_INIT_DONE_WIDTH));
    return 0;
  end

  if (wr_rsp_credit_vld_width > `UPLI_MAX_WR_RSP_CREDIT_VLD_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("wr_rsp_credit_vld_width=%0d > UPLI_MAX_WR_RSP_CREDIT_VLD_WIDTH=%0d",
                         wr_rsp_credit_vld_width, `UPLI_MAX_WR_RSP_CREDIT_VLD_WIDTH));
    return 0;
  end

  if (wr_rsp_credit_pool_width > `UPLI_MAX_WR_RSP_CREDIT_POOL_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("wr_rsp_credit_pool_width=%0d > UPLI_MAX_WR_RSP_CREDIT_POOL_WIDTH=%0d",
                         wr_rsp_credit_pool_width, `UPLI_MAX_WR_RSP_CREDIT_POOL_WIDTH));
    return 0;
  end

  if (wr_rsp_credit_port_vc_width > `UPLI_MAX_WR_RSP_CREDIT_PORT0_VC_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("wr_rsp_credit_port_vc_width=%0d > UPLI_MAX_WR_RSP_CREDIT_PORT0_VC_WIDTH=%0d",
                         wr_rsp_credit_port_vc_width, `UPLI_MAX_WR_RSP_CREDIT_PORT0_VC_WIDTH));
    return 0;
  end

  if (wr_rsp_credit_port_num_width > `UPLI_MAX_WR_RSP_CREDIT_PORT0_NUM_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("wr_rsp_credit_port_num_width=%0d > UPLI_MAX_WR_RSP_CREDIT_PORT0_NUM_WIDTH=%0d",
                         wr_rsp_credit_port_num_width, `UPLI_MAX_WR_RSP_CREDIT_PORT0_NUM_WIDTH));
    return 0;
  end

  // ============================================================
  // Read Response + Credit
  // ============================================================
  if (rd_rsp_port_id_width > `UPLI_MAX_RD_RSP_PORT_ID_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("rd_rsp_port_id_width=%0d > UPLI_MAX_RD_RSP_PORT_ID_WIDTH=%0d",
                         rd_rsp_port_id_width, `UPLI_MAX_RD_RSP_PORT_ID_WIDTH));
    return 0;
  end

  if (rd_rsp_auth_tag_width > `UPLI_MAX_RD_RSP_AUTH_TAG_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("rd_rsp_auth_tag_width=%0d > UPLI_MAX_RD_RSP_AUTH_TAG_WIDTH=%0d",
                         rd_rsp_auth_tag_width, `UPLI_MAX_RD_RSP_AUTH_TAG_WIDTH));
    return 0;
  end

  if (rd_rsp_src_phys_acc_id_width > `UPLI_MAX_RD_RSP_SRC_PHYS_ACC_ID_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("rd_rsp_src_phys_acc_id_width=%0d > UPLI_MAX_RD_RSP_SRC_PHYS_ACC_ID_WIDTH=%0d",
                         rd_rsp_src_phys_acc_id_width, `UPLI_MAX_RD_RSP_SRC_PHYS_ACC_ID_WIDTH));
    return 0;
  end

  if (rd_rsp_dst_phys_acc_id_width > `UPLI_MAX_RD_RSP_DST_PHYS_ACC_ID_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("rd_rsp_dst_phys_acc_id_width=%0d > UPLI_MAX_RD_RSP_DST_PHYS_ACC_ID_WIDTH=%0d",
                         rd_rsp_dst_phys_acc_id_width, `UPLI_MAX_RD_RSP_DST_PHYS_ACC_ID_WIDTH));
    return 0;
  end

  if (rd_rsp_tag_width > `UPLI_MAX_RD_RSP_TAG_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("rd_rsp_tag_width=%0d > UPLI_MAX_RD_RSP_TAG_WIDTH=%0d",
                         rd_rsp_tag_width, `UPLI_MAX_RD_RSP_TAG_WIDTH));
    return 0;
  end

  if (rd_rsp_num_beats_width > `UPLI_MAX_RD_RSP_NUM_BEATS_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("rd_rsp_num_beats_width=%0d > UPLI_MAX_RD_RSP_NUM_BEATS_WIDTH=%0d",
                         rd_rsp_num_beats_width, `UPLI_MAX_RD_RSP_NUM_BEATS_WIDTH));
    return 0;
  end

  if (rd_rsp_data_width > `UPLI_MAX_RD_RSP_DATA_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("rd_rsp_data_width=%0d > UPLI_MAX_RD_RSP_DATA_WIDTH=%0d",
                         rd_rsp_data_width, `UPLI_MAX_RD_RSP_DATA_WIDTH));
    return 0;
  end

  if (rd_rsp_status_width > `UPLI_MAX_RD_RSP_STATUS_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("rd_rsp_status_width=%0d > UPLI_MAX_RD_RSP_STATUS_WIDTH=%0d",
                         rd_rsp_status_width, `UPLI_MAX_RD_RSP_STATUS_WIDTH));
    return 0;
  end

  if (rd_rsp_offset_width > `UPLI_MAX_RD_RSP_OFFSET_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("rd_rsp_offset_width=%0d > UPLI_MAX_RD_RSP_OFFSET_WIDTH=%0d",
                         rd_rsp_offset_width, `UPLI_MAX_RD_RSP_OFFSET_WIDTH));
    return 0;
  end

  if (rd_rsp_vc_width > `UPLI_MAX_RD_RSP_VC_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("rd_rsp_vc_width=%0d > UPLI_MAX_RD_RSP_VC_WIDTH=%0d",
                         rd_rsp_vc_width, `UPLI_MAX_RD_RSP_VC_WIDTH));
    return 0;
  end

  if (rd_rsp_credit_init_done_width > `UPLI_MAX_RD_RSP_CREDIT_INIT_DONE_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("rd_rsp_credit_init_done_width=%0d > UPLI_MAX_RD_RSP_CREDIT_INIT_DONE_WIDTH=%0d",
                         rd_rsp_credit_init_done_width, `UPLI_MAX_RD_RSP_CREDIT_INIT_DONE_WIDTH));
    return 0;
  end

  if (rd_rsp_credit_vld_width > `UPLI_MAX_RD_RSP_CREDIT_VLD_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("rd_rsp_credit_vld_width=%0d > UPLI_MAX_RD_RSP_CREDIT_VLD_WIDTH=%0d",
                         rd_rsp_credit_vld_width, `UPLI_MAX_RD_RSP_CREDIT_VLD_WIDTH));
    return 0;
  end

  if (rd_rsp_credit_pool_width > `UPLI_MAX_RD_RSP_CREDIT_POOL_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("rd_rsp_credit_pool_width=%0d > UPLI_MAX_RD_RSP_CREDIT_POOL_WIDTH=%0d",
                         rd_rsp_credit_pool_width, `UPLI_MAX_RD_RSP_CREDIT_POOL_WIDTH));
    return 0;
  end

  if (rd_rsp_credit_port_vc_width > `UPLI_MAX_RD_RSP_CREDIT_PORT0_VC_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("rd_rsp_credit_port_vc_width=%0d > UPLI_MAX_RD_RSP_CREDIT_PORT0_VC_WIDTH=%0d",
                         rd_rsp_credit_port_vc_width, `UPLI_MAX_RD_RSP_CREDIT_PORT0_VC_WIDTH));
    return 0;
  end

  if (rd_rsp_credit_port_num_width > `UPLI_MAX_RD_RSP_CREDIT_PORT0_NUM_WIDTH)  begin
    `uvm_error($sformatf("%0s | is_valid CFG", get_full_name()),
               $sformatf("rd_rsp_credit_port_num_width=%0d > UPLI_MAX_RD_RSP_CREDIT_PORT0_NUM_WIDTH=%0d",
                         rd_rsp_credit_port_num_width, `UPLI_MAX_RD_RSP_CREDIT_PORT0_NUM_WIDTH));
    return 0;
  end

  return 1;

endfunction: is_valid

`endif // UALINK_UPLI_CONFIG_SV
