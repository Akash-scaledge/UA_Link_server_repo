`ifndef UALINK_UPLI_COVERAGE_SV
`define UALINK_UPLI_COVERAGE_SV

// ----------------------------------------------------------------------------
// ualink_upli_coverage : functional coverage of one UPLI link
//
//   One object per link, created by ualink_station_env. It looks at the signals of the
//   link, one clock at a time, and changes nothing. A callback on the two drivers tells
//   when a beat is ready, so that waiting for credits can be seen.
//
//   Coverpoints have the names of the sheet "Coverage bins" of the feature list. All links
//   count together (merge_instances): a bin is hit when it was hit on any link.
//   Bins of features that the VIP does not have yet are not here, see README.
//
//   make cov makes the report.
// ----------------------------------------------------------------------------
typedef class ualink_upli_coverage;

// One Request that waits for its response
class ualink_upli_cov_req;
  bit [5:0]    cmd;
  bit [63:0]   addr;
  int unsigned tag, port, vc;
  int unsigned beats;            // of write data
  longint      order;            // number of the Request on this link
  longint      last_data_clk;
endclass: ualink_upli_cov_req

// Tells the coverage when a driver gets something to send and when it sends it
class ualink_upli_coverage_cb extends ualink_upli_callback;

  `uvm_object_utils(ualink_upli_coverage_cb)

  ualink_upli_coverage cov;

  function new(string name = "ualink_upli_coverage_cb");
    super.new(name);
  endfunction

  extern virtual function void pre_queue(uvm_component drv, ualink_upli_transaction xact, ref bit drop);
  extern virtual function void pre_drive(uvm_component drv, ualink_upli_transaction xact);

endclass: ualink_upli_coverage_cb

class ualink_upli_coverage extends uvm_component;

  `uvm_component_utils(ualink_upli_coverage)

  // Set by the env before end_of_elaboration
  virtual ualink_upli_orignator_interface vif;       // sees all channels of the link
  int unsigned                            num_ports = 1;
  ualink_upli_originator_agent            orig_agent;
  ualink_upli_completer_agent             comp_agent;

  // Channels, also the order of upli_credit_ch_e: 0 Request, 1 OrigData, 2 WrRsp, 3 RdRsp

  // ---- state of the link ------------------------------------------------------
  protected longint             m_clk;               // clocks since the start
  protected int                 m_since_reset;       // clock edges since reset was released, 0 = in reset
  protected longint             m_req_rise[2];       // clock of the ClkReq edge, 0 = originator, 1 = completer
  protected bit                 m_acked[2];
  protected bit                 m_first_seen;        // a Request was sent since reset
  protected bit                 m_drop[2];
  protected ualink_upli_cov_req m_open[int];         // waiting for a response, by {port, tag}
  protected ualink_upli_cov_req m_wr[4];             // write data is being sent, per port
  protected int unsigned        m_wr_left[4], m_rd_left[4];
  protected longint             m_wr_end[4];         // clock of the last write data beat
  protected bit                 m_tag_used[int];
  protected longint             m_num_req;
  protected bit                 m_init_done[4][4], m_init_pool[4][4], m_init_vc[4][4];   // [channel][port]
  protected ualink_upli_transaction m_ready[3][4][$];   // Requests, WrRsp, RdRsp not sent yet, per port
  protected int unsigned        m_stall[4][4];       // clocks without a credit, [channel][port]

  // ===========================================================================
  // Connection, reset, ports
  // ===========================================================================
  covergroup cg_clkreq with function sample(int delay);
    type_option.merge_instances = 1;
    cp_clkreq_delay: coverpoint delay {
      bins next_clock = {1};  bins few = {[2:5]};  bins more = {[6:$]};
    }
  endgroup

  covergroup cg_clkack with function sample(int delay);
    type_option.merge_instances = 1;
    cp_ack_delay: coverpoint delay {
      bins fast = {[0:1]};  bins few = {[2:5]};  bins more = {[6:$]};
    }
  endgroup

  covergroup cg_first_req with function sample(int first);
    type_option.merge_instances = 1;
    cp_first_req: coverpoint first { bins originator = {0};  bins completer = {1};  bins same_clock = {2}; }
  endgroup

  covergroup cg_wait_req with function sample(bit waits);
    type_option.merge_instances = 1;
    cp_wait_req: coverpoint waits { bins no = {0};  bins yes = {1}; }
  endgroup

  covergroup cg_reset with function sample(int state);
    type_option.merge_instances = 1;
    cp_reset_state: coverpoint state {
      bins idle = {0};  bins request = {1};  bins write_data = {2};  bins read_data = {3};
      bins responses_outstanding = {4};  bins credits_returned = {5};
    }
  endgroup

  covergroup cg_mode with function sample(int ports, int first_port);
    type_option.merge_instances = 1;
    cp_mode: coverpoint ports { bins x4_1_port = {1};  bins x2_2_ports = {2};  bins x1_4_ports = {4}; }
    cp_first_port: coverpoint first_port iff (ports == 4) { bins port[] = {[0:3]}; }
  endgroup

  covergroup cg_overlap with function sample(int ports);
    type_option.merge_instances = 1;
    cp_overlap: coverpoint ports { bins ports[] = {[1:4]}; }
  endgroup

  // ===========================================================================
  // Requests
  // ===========================================================================
  covergroup cg_request with function sample(bit [5:0] cmd, int vc, int asi, int tag);
    type_option.merge_instances = 1;
    cp_cmd: coverpoint cmd {
      bins Read     = {UPLI_CMD_READ};           bins Write        = {UPLI_CMD_WRITE};
      bins WriteFull = {UPLI_CMD_WRITE_FULL};    bins WriteMessage = {UPLI_CMD_WRITE_MESSAGE};
      bins AtomicR  = {UPLI_CMD_ATOMIC_RETURN};  bins AtomicNR     = {UPLI_CMD_ATOMIC_NO_RETURN};
    }
    cp_vc:    coverpoint vc  { bins vc[]  = {[0:3]}; }
    cp_asi:   coverpoint asi { bins asi[] = {[0:3]}; }
    cp_tag:   coverpoint tag { bins zero = {0};  bins middle = {[1:2046]};  bins highest = {2047}; }
    x_cmd_vc: cross cp_cmd, cp_vc;
  endgroup

  // first_dw = first doubleword in its 64 bytes, blocks = 64-byte blocks that are touched
  covergroup cg_read with function sample(int first_dw, int num_dw, int blocks, bit [7:0] attr);
    type_option.merge_instances = 1;
    cp_start:  coverpoint first_dw { bins first = {0};  bins middle = {[1:14]};  bins last = {15}; }
    cp_len:    coverpoint num_dw {
      bins one = {1};  bins below_64_bytes = {[2:15]};  bins is_64_bytes = {16};
      bins above_64_bytes = {[17:63]};  bins is_256_bytes = {64};
    }
    cp_blocks: coverpoint blocks { bins blocks[] = {[1:4]}; }
    x_start_blocks: cross cp_start, cp_blocks;
    cp_first_be: coverpoint attr[3:0] { bins all = {15};  bins part = {[1:14]};  bins none = {0}; }
    cp_last_be:  coverpoint attr[7:4] iff (num_dw > 1) { bins all = {15};  bins part = {[1:14]};  bins none = {0}; }
    cp_one_dw:   coverpoint (num_dw == 1) { bins no = {0};  bins yes = {1}; }
  endgroup

  covergroup cg_write with function sample(int first_dw, int num_dw);
    type_option.merge_instances = 1;
    cp_wr_start: coverpoint first_dw { bins first = {0};  bins middle = {[1:14]};  bins last = {15}; }
    cp_wr_len:   coverpoint num_dw {
      bins one = {1};  bins below_64_bytes = {[2:15]};  bins is_64_bytes = {16};
      bins above_64_bytes = {[17:63]};  bins is_256_bytes = {64};
    }
  endgroup

  covergroup cg_write_full with function sample(int bytes);
    type_option.merge_instances = 1;
    cp_wf_size: coverpoint bytes { bins bytes[] = {64, 128, 192, 256}; }
  endgroup

  // enables: 0 = none, 1 = some, 2 = all
  covergroup cg_write_be with function sample(int beats, int enables);
    type_option.merge_instances = 1;
    cp_wr_beats: coverpoint beats { bins beats[] = {[1:4]}; option.weight = 0; }   // only for the cross
    cp_be: coverpoint enables { bins none = {0};  bins part = {1};  bins all = {2}; }
    x_beats_be: cross cp_wr_beats, cp_be;
  endgroup

  covergroup cg_write_burst with function sample(int beats, int gap);
    type_option.merge_instances = 1;
    cp_beats: coverpoint beats { bins beats[] = {[1:4]}; }
    // unused turns of the port between two Writes, -1 = first Write
    cp_gap: coverpoint gap { bins back_to_back = {0};  bins few = {[1:3]};  bins more = {[4:$]}; }
  endgroup

  covergroup cg_message with function sample(bit [7:0] msg_type, int beats);
    type_option.merge_instances = 1;
    cp_msg_type: coverpoint msg_type {
      bins nop = {8'h00};  bins keyroll_request = {8'h01};  bins keyroll_rdrsp = {8'h02};
      bins keyroll_wrrsp = {8'h03};  bins vendor = {[8'hF0:8'hFF]};
    }
    cp_msg_beats: coverpoint beats iff (msg_type >= 8'hF0) { bins beats[] = {[1:4]}; }
  endgroup

  covergroup cg_atomic with function sample(bit [5:0] cmd, bit [1:0] opsize);
    type_option.merge_instances = 1;
    cp_atomic: coverpoint cmd {
      bins AtomicR = {UPLI_CMD_ATOMIC_RETURN};  bins AtomicNR = {UPLI_CMD_ATOMIC_NO_RETURN};
    }
    cp_opsize: coverpoint opsize {
      bins is_32_bit = {0};  bins is_64_bit = {1};  bins is_16_bit = {2};  bins is_8_bit = {3};
    }
    x_atomic_size: cross cp_atomic, cp_opsize;
  endgroup

  covergroup cg_region_end with function sample(bit at_end);
    type_option.merge_instances = 1;
    cp_end: coverpoint at_end { bins before_the_end = {0};  bins at_the_end = {1}; }
  endgroup

  covergroup cg_illegal with function sample(int rule);
    type_option.merge_instances = 1;
    cp_illegal: coverpoint rule {
      bins crosses_256_bytes = {0};  bins write_full_not_aligned = {1};
      bins beats_against_length = {2};  bins tag_in_use = {3};
    }
  endgroup

  covergroup cg_outstanding with function sample(int waiting, bit reuse);
    type_option.merge_instances = 1;
    cp_outstanding: coverpoint waiting {
      bins one = {1};  bins few = {[2:8]};  bins many = {[9:64]};  bins more = {[65:$]};
    }
    cp_tag_reuse: coverpoint reuse { bins no = {0};  bins yes = {1}; }
  endgroup

  // Two Requests that wait in one 256-byte region on one VC: {new one reads, old one reads}
  covergroup cg_pair with function sample(bit [1:0] kind);
    type_option.merge_instances = 1;
    cp_pair: coverpoint kind {
      bins write_after_write = {0};  bins write_after_read = {1};
      bins read_after_write  = {2};  bins read_after_read  = {3};
    }
  endgroup

  covergroup cg_rsp_order with function sample(bit overtakes);
    type_option.merge_instances = 1;
    cp_rsp_order: coverpoint overtakes { bins same_order = {0};  bins different_order = {1}; }
  endgroup

  // ===========================================================================
  // Responses
  // ===========================================================================
  covergroup cg_wr_rsp with function sample(int vc, bit [3:0] status);
    type_option.merge_instances = 1;
    cp_wr_vc:     coverpoint vc { bins vc[] = {[0:3]}; }
    cp_wr_status: coverpoint status {
      bins okay = {0};  bins target_abort = {2};  bins decode_error = {3};
      bins protection_violation = {6};  bins completion_timeout = {8};
    }
  endgroup

  covergroup cg_wr_latency with function sample(int clocks);
    type_option.merge_instances = 1;
    cp_wr_latency: coverpoint clocks { bins one = {1};  bins few = {[2:10]};  bins more = {[11:$]}; }
  endgroup

  covergroup cg_rd_rsp with function sample(int beats, int vc, bit [3:0] status);
    type_option.merge_instances = 1;
    cp_rd_beats:  coverpoint beats { bins beats[] = {[1:4]}; }
    cp_rd_vc:     coverpoint vc    { bins vc[]    = {[0:3]}; }
    cp_rd_status: coverpoint status {
      bins okay = {0};  bins target_abort = {2};  bins decode_error = {3};
      bins protection_violation = {6};  bins completion_timeout = {8};
    }
    x_err_beats: cross cp_rd_status, cp_rd_beats { ignore_bins no_error = binsof(cp_rd_status.okay); }
  endgroup

  // ===========================================================================
  // Credits
  // ===========================================================================
  covergroup cg_credit_init with function sample(int ch, int kind);
    type_option.merge_instances = 1;
    cp_init_ch: coverpoint ch {
      bins request = {0};  bins orig_data = {1};  bins wr_rsp = {2};  bins rd_rsp = {3};
    }
    cp_init_kind: coverpoint kind { bins pool_only = {1};  bins vc_only = {2};  bins both = {3}; }
    x_init: cross cp_init_ch, cp_init_kind;
  endgroup

  covergroup cg_early with function sample(int ch);
    type_option.merge_instances = 1;
    cp_early: coverpoint ch {
      bins request = {0};  bins orig_data = {1};  bins wr_rsp = {2};  bins rd_rsp = {3};
    }
  endgroup

  // kind: 0 = Pool, 1 to 4 = VC 0 to VC 3
  covergroup cg_credit_use with function sample(int ch, int kind);
    type_option.merge_instances = 1;
    cp_use_ch: coverpoint ch {                                       // only for the cross
      bins request = {0};  bins orig_data = {1};  bins wr_rsp = {2};  bins rd_rsp = {3};
      option.weight = 0;
    }
    cp_kind: coverpoint kind { bins pool = {0};  bins vc0 = {1};  bins vc1 = {2};  bins vc2 = {3};  bins vc3 = {4}; }
    x_ch_kind: cross cp_use_ch, cp_kind;
  endgroup

  // Not the initial credits
  covergroup cg_credit_return with function sample(int ch, int num, int port);
    type_option.merge_instances = 1;
    cp_ret_ch: coverpoint ch {                                       // only for the crosses
      bins request = {0};  bins orig_data = {1};  bins wr_rsp = {2};  bins rd_rsp = {3};
      option.weight = 0;
    }
    cp_ret_num:     coverpoint num  { bins credits[] = {[1:4]}; }
    cp_credit_port: coverpoint port { bins port[]    = {[0:3]}; }
    x_ret:     cross cp_ret_ch, cp_ret_num;
    x_ch_port: cross cp_ret_ch, cp_credit_port;
  endgroup

  covergroup cg_stall with function sample(int ch, int clocks);
    type_option.merge_instances = 1;
    cp_stall: coverpoint ch {
      bins request = {0};  bins orig_data = {1};  bins wr_rsp = {2};  bins rd_rsp = {3};
    }
    cp_stall_len: coverpoint clocks { bins short_wait = {[1:10]};  bins middle = {[11:100]};  bins long_wait = {[101:$]}; }
  endgroup

  // ===========================================================================
  // Errors
  // ===========================================================================
  covergroup cg_parity with function sample(int sig);
    type_option.merge_instances = 1;
    cp_par_sig: coverpoint sig { bins sig[] = {[0:UPLI_PAR_NUM-1]}; }   // numbers of upli_parity_e
  endgroup

  covergroup cg_poison with function sample(int beat, bit is_read);
    type_option.merge_instances = 1;
    cp_poison_beat: coverpoint beat    { bins beat[] = {[0:3]}; }
    cp_poison_dir:  coverpoint is_read { bins write_data = {0};  bins read_data = {1}; }
    x_poison: cross cp_poison_beat, cp_poison_dir;
  endgroup

  covergroup cg_drop with function sample(int side, bit waiting);
    type_option.merge_instances = 1;
    cp_drop_side:  coverpoint side    { bins originator = {0};  bins completer = {1}; }
    cp_drop_state: coverpoint waiting { bins idle = {0};  bins requests_outstanding = {1}; }
  endgroup

  // ===========================================================================
  function new(string name = "ualink_upli_coverage", uvm_component parent = null);
    super.new(name, parent);
    cg_clkreq        = new();
    cg_clkack        = new();
    cg_first_req     = new();
    cg_wait_req      = new();
    cg_reset         = new();
    cg_mode          = new();
    cg_overlap       = new();
    cg_request       = new();
    cg_read          = new();
    cg_write         = new();
    cg_write_full    = new();
    cg_write_be      = new();
    cg_write_burst   = new();
    cg_message       = new();
    cg_atomic        = new();
    cg_region_end    = new();
    cg_illegal       = new();
    cg_outstanding   = new();
    cg_pair          = new();
    cg_rsp_order     = new();
    cg_wr_rsp        = new();
    cg_wr_latency    = new();
    cg_rd_rsp        = new();
    cg_credit_init   = new();
    cg_early         = new();
    cg_credit_use    = new();
    cg_credit_return = new();
    cg_stall         = new();
    cg_parity        = new();
    cg_poison        = new();
    cg_drop          = new();
    clear();
  endfunction

  // Requests on this link that wait for their response
  virtual function int unsigned num_outstanding();
    return m_open.num();
  endfunction

  virtual function void end_of_elaboration_phase(uvm_phase phase);
    ualink_upli_coverage_cb cb;
    super.end_of_elaboration_phase(phase);
    cb     = ualink_upli_coverage_cb::type_id::create("cb");
    cb.cov = this;
    if (orig_agent.orig_driver != null) ualink_upli_orig_drv_cbs::add(orig_agent.orig_driver, cb);
    if (comp_agent.comp_driver != null) ualink_upli_comp_drv_cbs::add(comp_agent.comp_driver, cb);
  endfunction

  virtual task run_phase(uvm_phase phase);
    forever begin
      // At the clock edge the clocking blocks still hold the values of the clock before, for
      // all signals alike
      @(posedge vif.upli_clk);
      m_clk++;
      if (vif.upli_resetn === 1'b1) begin
        m_since_reset++;
        if (m_since_reset > 1) check_clock();
      end
      else begin
        if (m_since_reset > 1) sample_reset();
        clear();
      end
    end
  endtask

  protected virtual function void clear();
    m_since_reset = 0;
    m_first_seen  = 0;
    m_open.delete();
    m_tag_used.delete();
    foreach (m_req_rise[i]) begin
      m_req_rise[i] = -1;
      m_acked[i]    = 0;
      m_drop[i]     = 0;
    end
    for (int p = 0; p < 4; p++) begin
      m_wr[p]      = null;
      m_wr_left[p] = 0;
      m_rd_left[p] = 0;
      m_wr_end[p]  = -1;
      for (int g = 0; g < 3; g++) m_ready[g][p].delete();
      for (int c = 0; c < 4; c++) begin
        m_init_done[c][p] = 0;
        m_init_pool[c][p] = 0;
        m_init_vc[c][p]   = 0;
        m_stall[c][p]     = 0;
      end
    end
  endfunction

  protected function int id(int unsigned port, int unsigned tag);
    return int'((port << 16) | tag);
  endfunction

  // ===========================================================================
  // One clock
  // ===========================================================================
  protected virtual function void check_clock();
    int unsigned open_ports = 0;
    check_handshake();
    check_credits(0, vif.upli_orignator_mon_cb.req_credit_vld, vif.upli_orignator_mon_cb.req_credit_pool,
                  vif.upli_orignator_mon_cb.req_credit_init_done,
                  {vif.upli_orignator_mon_cb.req_credit_port3_num, vif.upli_orignator_mon_cb.req_credit_port2_num,
                   vif.upli_orignator_mon_cb.req_credit_port1_num, vif.upli_orignator_mon_cb.req_credit_port0_num});
    check_credits(1, vif.upli_orignator_mon_cb.orig_data_credit_vld, vif.upli_orignator_mon_cb.orig_data_credit_pool,
                  vif.upli_orignator_mon_cb.orig_data_credit_init_done,
                  {vif.upli_orignator_mon_cb.orig_data_credit_port3_num, vif.upli_orignator_mon_cb.orig_data_credit_port2_num,
                   vif.upli_orignator_mon_cb.orig_data_credit_port1_num, vif.upli_orignator_mon_cb.orig_data_credit_port0_num});
    check_credits(2, vif.upli_orignator_mon_cb.wr_rsp_credit_vld, vif.upli_orignator_mon_cb.wr_rsp_credit_pool,
                  vif.upli_orignator_mon_cb.wr_rsp_credit_init_done,
                  {vif.upli_orignator_mon_cb.wr_rsp_credit_port3_num, vif.upli_orignator_mon_cb.wr_rsp_credit_port2_num,
                   vif.upli_orignator_mon_cb.wr_rsp_credit_port1_num, vif.upli_orignator_mon_cb.wr_rsp_credit_port0_num});
    check_credits(3, vif.upli_orignator_mon_cb.rd_rsp_credit_vld, vif.upli_orignator_mon_cb.rd_rsp_credit_pool,
                  vif.upli_orignator_mon_cb.rd_rsp_credit_init_done,
                  {vif.upli_orignator_mon_cb.rd_rsp_credit_port3_num, vif.upli_orignator_mon_cb.rd_rsp_credit_port2_num,
                   vif.upli_orignator_mon_cb.rd_rsp_credit_port1_num, vif.upli_orignator_mon_cb.rd_rsp_credit_port0_num});
    check_errors();
    if (vif.upli_orignator_mon_cb.req_valid     === 1'b1) on_request();
    if (vif.upli_orignator_mon_cb.orig_data_vld === 1'b1) on_orig_data();
    if (vif.upli_orignator_mon_cb.wr_rsp_vld    === 1'b1) on_wr_rsp();
    if (vif.upli_orignator_mon_cb.rd_rsp_vld    === 1'b1) on_rd_rsp();
    for (int p = 0; p < 4; p++) if (m_wr_left[p] != 0 || m_rd_left[p] != 0) open_ports++;
    if (open_ports != 0) cg_overlap.sample(open_ports);
    check_stalls();
  endfunction

  protected virtual function void check_handshake();
    bit [1:0] clk_req = {vif.upli_orignator_mon_cb.comp_clk_req === 1'b1, vif.upli_orignator_mon_cb.orig_clk_req === 1'b1};
    // ClkAck that answers clk_req[i]
    bit [1:0] clk_ack = {vif.upli_orignator_mon_cb.orig_clk_ack === 1'b1, vif.upli_orignator_mon_cb.comp_clk_ack === 1'b1};
    bit       none    = (m_req_rise[0] < 0 && m_req_rise[1] < 0);
    foreach (m_req_rise[i]) begin
      if (clk_req[i] && m_req_rise[i] < 0) begin
        m_req_rise[i] = m_clk;
        // the values are one clock old, and they were driven one clock before that at the earliest
        cg_clkreq.sample(m_since_reset - 2);
      end
      if (clk_req[i] && clk_ack[i] && !m_acked[i]) begin
        m_acked[i] = 1;
        cg_clkack.sample(int'(m_clk - m_req_rise[i]));
      end
    end
    if (none && clk_req != 0) cg_first_req.sample((clk_req == 2'b11) ? 2 : (clk_req[0] ? 0 : 1));
  endfunction

  protected virtual function void check_credits(int ch, bit [3:0] vld, bit [3:0] pool, bit [3:0] init_done, bit [7:0] num);
    for (int p = 0; p < 4; p++) begin
      if (vld[p] && init_done[p]) cg_credit_return.sample(ch, int'(num[2*p +: 2]) + 1, p);
      if (vld[p] && !init_done[p]) begin
        if (pool[p]) m_init_pool[ch][p] = 1;
        else         m_init_vc[ch][p]   = 1;
      end
      if (init_done[p] && !m_init_done[ch][p]) begin
        m_init_done[ch][p] = 1;
        cg_credit_init.sample(ch, int'({m_init_vc[ch][p], m_init_pool[ch][p]}));
      end
    end
  endfunction

  // The parity errors that the receivers see, and the start of Drop Mode
  protected virtual function void check_errors();
    upli_parity_vec_t errs = orig_agent.monitor_common.rx_parity_errs() | comp_agent.monitor_common.rx_parity_errs();
    bit [1:0]         drop = {comp_agent.monitor_common.drop_mode, orig_agent.monitor_common.drop_mode};
    if (errs != 0) for (int s = 0; s < UPLI_PAR_NUM; s++) if (errs[s]) cg_parity.sample(s);
    foreach (m_drop[i]) begin
      if (!drop[i] || m_drop[i]) continue;
      m_drop[i] = 1;
      cg_drop.sample(i, m_open.num() != 0);
      for (int p = 0; p < 4; p++)            // the driver discards what was not sent
        for (int g = 0; g < 3; g++) if ((g == 0) == (i == 0)) m_ready[g][p].delete();
    end
  endfunction

  // Reset falls: what was going on in the last clock before it
  protected virtual function void sample_reset();
    bit [5:1] active;
    active[1] = (vif.upli_orignator_mon_cb.req_valid     === 1'b1);
    active[2] = (vif.upli_orignator_mon_cb.orig_data_vld === 1'b1);
    active[3] = (vif.upli_orignator_mon_cb.rd_rsp_vld    === 1'b1);
    active[4] = (m_open.num() != 0);
    active[5] = ((vif.upli_orignator_mon_cb.req_credit_vld    | vif.upli_orignator_mon_cb.orig_data_credit_vld |
                  vif.upli_orignator_mon_cb.wr_rsp_credit_vld | vif.upli_orignator_mon_cb.rd_rsp_credit_vld) !== 4'b0000);
    if (active == 0) cg_reset.sample(0);
    for (int i = 1; i <= 5; i++) if (active[i]) cg_reset.sample(i);
  endfunction

  // ===========================================================================
  // Beats
  // ===========================================================================
  protected virtual function void use_credit(int ch, bit pool, int vc);
    cg_credit_use.sample(ch, pool ? 0 : vc + 1);
  endfunction

  protected virtual function void on_request();
    ualink_upli_cov_req r = new();
    int unsigned bytes, start, num_dw, blocks, k;
    bit [7:0]    attr = vif.upli_orignator_mon_cb.req_attr;
    r.cmd           = vif.upli_orignator_mon_cb.req_cmd;
    r.addr          = 64'(vif.upli_orignator_mon_cb.req_addr);
    r.tag           = vif.upli_orignator_mon_cb.req_tag;
    r.port          = vif.upli_orignator_mon_cb.req_port_id;
    r.vc            = vif.upli_orignator_mon_cb.req_vc;
    r.beats         = r.cmd[5] ? vif.upli_orignator_mon_cb.req_num_beats + 1 : 0;
    r.order         = m_num_req++;
    r.last_data_clk = -1;
    num_dw = vif.upli_orignator_mon_cb.req_len + 1;
    bytes  = num_dw * 4;
    start  = r.addr[5:2];
    blocks = (r.addr[5:0] + bytes + 63) / 64;
    k      = id(r.port, r.tag);

    if (!m_first_seen) cg_mode.sample(num_ports, r.port);
    m_first_seen = 1;
    cg_request.sample(r.cmd, r.vc, vif.upli_orignator_mon_cb.req_asi, r.tag);
    use_credit(0, vif.upli_orignator_mon_cb.req_pool, r.vc);

    case (r.cmd)
      UPLI_CMD_READ:          cg_read.sample(start, num_dw, blocks, attr);
      UPLI_CMD_WRITE:         cg_write.sample(start, num_dw);
      UPLI_CMD_WRITE_FULL:    cg_write_full.sample(bytes);
      UPLI_CMD_WRITE_MESSAGE: cg_message.sample(vif.upli_orignator_mon_cb.req_meta_data, r.beats);
      UPLI_CMD_ATOMIC_RETURN,
      UPLI_CMD_ATOMIC_NO_RETURN: cg_atomic.sample(r.cmd, attr[3:2]);
      default: ;
    endcase
    if (r.cmd inside {UPLI_CMD_READ, UPLI_CMD_WRITE, UPLI_CMD_WRITE_FULL}) begin
      if (r.addr[7:0] + bytes > 256) cg_illegal.sample(0);
      else                           cg_region_end.sample(r.addr[7:0] + bytes == 256);
      if (r.cmd == UPLI_CMD_WRITE_FULL && (r.addr[5:0] != 0 || bytes % 64 != 0)) cg_illegal.sample(1);
      if (r.cmd != UPLI_CMD_READ && r.beats != blocks) cg_illegal.sample(2);
    end

    // Requests that still wait
    if (m_open.exists(k)) cg_illegal.sample(3);
    if (has_address(r))
      foreach (m_open[i])
        if (same_region(m_open[i], r)) cg_pair.sample({r.cmd == UPLI_CMD_READ, m_open[i].cmd == UPLI_CMD_READ});
    m_open[k] = r;
    cg_outstanding.sample(m_open.num(), m_tag_used.exists(k));
    m_tag_used[k] = 1;

    if (r.cmd[5]) begin
      cg_write_burst.sample(r.beats, (m_wr_end[r.port] < 0) ? -1 : int'((m_clk - m_wr_end[r.port]) / num_ports) - 1);
      m_wr[r.port]      = r;
      m_wr_left[r.port] = r.beats;
    end
  endfunction

  // Reserved in a Write Message
  protected function bit has_address(ualink_upli_cov_req r);
    return r.cmd != UPLI_CMD_WRITE_MESSAGE;
  endfunction

  protected function bit same_region(ualink_upli_cov_req a, ualink_upli_cov_req b);
    return has_address(a) && a.port == b.port && a.vc == b.vc && a.addr[63:8] == b.addr[63:8];
  endfunction

  protected virtual function void on_orig_data();
    int unsigned p = vif.upli_orignator_mon_cb.orig_data_port_id;
    use_credit(1, vif.upli_orignator_mon_cb.orig_data_pool, vif.upli_orignator_mon_cb.orig_data_vc);
    if (vif.upli_orignator_mon_cb.orig_data_error === 1'b1) cg_poison.sample(vif.upli_orignator_mon_cb.orig_data_offset, 0);
    if (m_wr_left[p] == 0) return;
    if (m_wr[p].cmd == UPLI_CMD_WRITE)
      cg_write_be.sample(m_wr[p].beats, (vif.upli_orignator_mon_cb.orig_data_byte_en === '1) ? 2 :
                                        (vif.upli_orignator_mon_cb.orig_data_byte_en === '0) ? 0 : 1);
    m_wr_left[p]--;
    m_wr[p].last_data_clk = m_clk;
    m_wr_end[p]           = m_clk;
  endfunction

  // The response of Request k is complete
  protected virtual function void close(int k);
    bit older, newer;
    ualink_upli_cov_req r;
    if (!m_open.exists(k)) return;
    r = m_open[k];
    if (has_address(r))
      foreach (m_open[i])
        if (i != k && same_region(m_open[i], r)) begin
          if (m_open[i].order < r.order) older = 1;
          else                           newer = 1;
        end
    if (older || newer) cg_rsp_order.sample(older);
    m_open.delete(k);
  endfunction

  protected virtual function void on_wr_rsp();
    int k = id(vif.upli_orignator_mon_cb.wr_rsp_port_id, vif.upli_orignator_mon_cb.wr_rsp_tag);
    use_credit(2, vif.upli_orignator_mon_cb.wr_rsp_pool, vif.upli_orignator_mon_cb.wr_rsp_vc);
    cg_wr_rsp.sample(vif.upli_orignator_mon_cb.wr_rsp_vc, vif.upli_orignator_mon_cb.wr_rsp_status);
    if (m_open.exists(k) && m_open[k].last_data_clk >= 0) cg_wr_latency.sample(int'(m_clk - m_open[k].last_data_clk));
    close(k);
  endfunction

  protected virtual function void on_rd_rsp();
    int unsigned p = vif.upli_orignator_mon_cb.rd_rsp_port_id;
    use_credit(3, vif.upli_orignator_mon_cb.rd_rsp_pool, vif.upli_orignator_mon_cb.rd_rsp_vc);
    if (vif.upli_orignator_mon_cb.rd_rsp_data_error === 1'b1) cg_poison.sample(vif.upli_orignator_mon_cb.rd_rsp_offset, 1);
    if (m_rd_left[p] == 0) begin                 // first beat
      m_rd_left[p] = vif.upli_orignator_mon_cb.rd_rsp_num_beats + 1;
      cg_rd_rsp.sample(m_rd_left[p], vif.upli_orignator_mon_cb.rd_rsp_vc, vif.upli_orignator_mon_cb.rd_rsp_status);
    end
    m_rd_left[p]--;
    if (m_rd_left[p] == 0) close(id(p, vif.upli_orignator_mon_cb.rd_rsp_tag));
  endfunction

  // ===========================================================================
  // Beats that wait in a driver
  // ===========================================================================
  // 0 = Request, 1 = WrRsp, 2 = RdRsp; -1 = nothing to send
  protected function int kind_of(ualink_upli_transaction x, output int unsigned p);
    p = 0;
    if (x.wr_rsp_vld) begin p = x.wr_rsp_port_id; return 1; end
    if (x.rd_rsp_vld) begin p = x.rd_rsp_port_id; return 2; end
    if (x.req_vld)    begin p = x.req_port_id;    return 0; end
    return -1;
  endfunction

  virtual function void on_ready(ualink_upli_transaction x);
    int unsigned p;
    int          g = kind_of(x, p);
    if (g < 0 || p >= num_ports || vif.upli_resetn !== 1'b1) return;   // also before the first clock after reset
    m_ready[g][p].push_back(x);
    case (g)
      0: begin
        cg_wait_req.sample(!(m_acked[0] && m_acked[1]));
        if (!orig_agent.active_common.upli_req_channel_credit_init_complete[p]) cg_early.sample(0);
        if (x.has_orig_data() && !orig_agent.active_common.upli_orig_data_channel_credit_init_complete[p]) cg_early.sample(1);
      end
      1: if (!comp_agent.active_common.upli_wr_rsp_channel_credit_init_complete[p]) cg_early.sample(2);
      default: if (!comp_agent.active_common.upli_rd_rsp_channel_credit_init_complete[p]) cg_early.sample(3);
    endcase
  endfunction

  virtual function void on_sent(ualink_upli_transaction x);
    int unsigned p;
    int          g = kind_of(x, p);
    int          c;
    if (g < 0) return;
    // x is the oldest one; what is before it was dropped by another callback
    while (m_ready[g][p].size() > 0) if (m_ready[g][p].pop_front() == x) break;
    c = (g == 0) ? 0 : g + 1;
    stall_ends(c, p);
    if (g == 0) stall_ends(1, p);
  endfunction

  protected function void stall_ends(int c, int unsigned p);
    if (m_stall[c][p] != 0) cg_stall.sample(c, m_stall[c][p]);
    m_stall[c][p] = 0;
  endfunction

  // Counts the clocks in which the next beat of a port has no credit. The rules are those of
  // the drivers: a Request uses the kind that ReqPool says, a response takes both kinds.
  protected virtual function void check_stalls();
    for (int unsigned p = 0; p < num_ports; p++) begin
      ualink_upli_transaction x;
      if (m_ready[0][p].size() > 0 && m_acked[0] && m_acked[1]) begin
        ualink_upli_orignator_active_common c = orig_agent.active_common;
        x = m_ready[0][p][0];
        if (c.credit_init_ok(c.upli_req_channel_credit_init_complete, p) &&
            (x.req_pool ? c.upli_req_channel_credit_pool[p] : c.upli_req_channel_credit_vc[p][x.req_vc]) < 1) m_stall[0][p]++;
        if (x.has_orig_data() && c.credit_init_ok(c.upli_orig_data_channel_credit_init_complete, p) &&
            (x.req_pool ? c.upli_orig_data_channel_credit_pool[p] : c.upli_orig_data_channel_credit_vc[p][x.req_vc])
             < int'(x.req_num_beats) + 1) m_stall[1][p]++;
      end
      if (m_ready[1][p].size() > 0) begin
        ualink_upli_completer_active_common c = comp_agent.active_common;
        x = m_ready[1][p][0];
        if (c.credit_init_ok(c.upli_wr_rsp_channel_credit_init_complete, p) &&
            c.upli_wr_rsp_channel_credit_pool[p] + c.upli_wr_rsp_channel_credit_vc[p][x.wr_rsp_vc] < 1) m_stall[2][p]++;
      end
      if (m_ready[2][p].size() > 0) begin
        ualink_upli_completer_active_common c = comp_agent.active_common;
        x = m_ready[2][p][0];
        if (c.credit_init_ok(c.upli_rd_rsp_channel_credit_init_complete, p) &&
            c.upli_rd_rsp_channel_credit_pool[p] + c.upli_rd_rsp_channel_credit_vc[p][x.rd_rsp_vc]
             < ((x.rd_rsp_data.size() == 0) ? 1 : x.rd_rsp_data.size())) m_stall[3][p]++;
      end
    end
  endfunction

endclass: ualink_upli_coverage

// ----------------------------------------------------------------------------
function void ualink_upli_coverage_cb::pre_queue(uvm_component drv, ualink_upli_transaction xact, ref bit drop);
  if (!drop) cov.on_ready(xact);
endfunction: pre_queue

function void ualink_upli_coverage_cb::pre_drive(uvm_component drv, ualink_upli_transaction xact);
  cov.on_sent(xact);
endfunction: pre_drive

`endif // UALINK_UPLI_COVERAGE_SV
