
`ifndef UALINK_UPLI_COMMON_SV
`define UALINK_UPLI_COMMON_SV

class ualink_upli_common;

  // Set when reset asserted
  protected bit is_reset;

  ualink_upli_config cfg;

  // Array to store credit for request channel per port and per VC
  int upli_req_channel_credit_vc[(2**`UPLI_MAX_REQ_PORT_ID_WIDTH)-1:0][2**(`UPLI_MAX_REQ_VC_WIDTH)-1:0];

  // Array to store request channel pool credit per port.
  int upli_req_channel_credit_pool[(2**`UPLI_MAX_REQ_PORT_ID_WIDTH)-1:0];

  // Array to store credit for orignator data channel per port and per VC
  int upli_orig_data_channel_credit_vc[(2**`UPLI_MAX_REQ_PORT_ID_WIDTH)-1:0][(2**`UPLI_MAX_REQ_VC_WIDTH)-1:0];

  // Array to store orignator data channel pool credit per port.
  int upli_orig_data_channel_credit_pool[(2**`UPLI_MAX_REQ_PORT_ID_WIDTH)-1:0];

  // Array to store credit for write response channel per port and per VC
  int upli_wr_rsp_channel_credit_vc[(2**`UPLI_MAX_REQ_PORT_ID_WIDTH)-1:0][2**(`UPLI_MAX_REQ_VC_WIDTH)-1:0];

  // Array to store write response channel pool credit per port.
  int upli_wr_rsp_channel_credit_pool[(2**`UPLI_MAX_REQ_PORT_ID_WIDTH)-1:0];

  // Array to store credit for read response channel per port and per VC
  int upli_rd_rsp_channel_credit_vc[(2**`UPLI_MAX_REQ_PORT_ID_WIDTH)-1:0][2**(`UPLI_MAX_REQ_VC_WIDTH)-1:0];

  // Array to store read response channel pool credit per port.
  int upli_rd_rsp_channel_credit_pool[(2**`UPLI_MAX_REQ_PORT_ID_WIDTH)-1:0];

  // Array to store status that initial credit for port finished for request channel
  bit [`UPLI_MAX_REQ_CREDIT_INIT_DONE_WIDTH-1:0] upli_req_channel_credit_init_done;

  // Array to store status that initial pool credit for port finished for orignator data channel
  bit [`UPLI_MAX_REQ_CREDIT_INIT_DONE_WIDTH-1:0] upli_orig_data_channel_credit_init_done;

  // Array to store status that initial credit for port finished for write response channel
  bit [`UPLI_MAX_REQ_CREDIT_INIT_DONE_WIDTH-1:0] upli_wr_rsp_channel_credit_init_done;

  // Array to store status that initial pool credit for port finished for read response channel
  bit [`UPLI_MAX_REQ_CREDIT_INIT_DONE_WIDTH-1:0] upli_rd_rsp_channel_credit_init_done;

  // [credit-init] Sender side of spec 2.6, per channel and per port: *_init_complete[p]
  //   goes to 1 once *CreditInitDone[p] was high for cfg.credit_init_done_cycles
  //   clocks in a row, and then stays 1 until reset (the signal is ignored).
  //   *_init_cnt = how many clocks in a row it has been high so far.
  bit [3:0] upli_req_channel_credit_init_complete;
  bit [3:0] upli_orig_data_channel_credit_init_complete;
  bit [3:0] upli_wr_rsp_channel_credit_init_complete;
  bit [3:0] upli_rd_rsp_channel_credit_init_complete;
  int       upli_req_channel_credit_init_cnt[4];
  int       upli_orig_data_channel_credit_init_cnt[4];
  int       upli_wr_rsp_channel_credit_init_cnt[4];
  int       upli_rd_rsp_channel_credit_init_cnt[4];

  // [credit-init] One clock of the rule above for one channel.
  extern virtual function void update_credit_init(bit [3:0] init_done, ref int cnt[4], ref bit [3:0] complete);

  // [credit-init] 1 = a sender may use this port of the channel whose
  //               *_init_complete is given (always 1 with cfg.wait_credit_init_done = 0).
  extern virtual function bit credit_init_ok(bit [3:0] complete, bit [1:0] port_id);

  bit is_orig_if_handshake_done;

  bit is_comp_if_handshake_done;

  // [credit-ret] Takes up to 4 credits of one kind (same Pool bit and same VC) from
  //              the front of a port's return queue for one cycle of a credit bus.
  //              Queue entries come from credit_ret_entry().
  extern virtual function void next_credit_return(ref int q[$], output bit vld, output bit pool,
                                                  output bit [1:0] vc, output bit [1:0] num);

  // [credit-init] Return queue entry for a received beat: its Pool bit and its VC,
  //               both played back with the credit (spec 2.6). 0..3 = VC credit of
  //               VC 0..3, 4..7 = Pool credit used by a beat on VC 0..3.
  extern virtual function int credit_ret_entry(bit pool, bit [1:0] vc);

  // [parity] 1 = Drop Mode (spec 3.1.3): entered on a UPLI Control Error when
  //          cfg.parity_drop_mode = 1. Received beats and credits are discarded and
  //          no new beat is sent, on all channels and ports, until reset.
  bit drop_mode;

  // [parity] Sender: 1 = invert the parity signal of the beat being driven now
  //          (cfg.parity_err_inj). Call once per beat; en = 0: nothing is sent.
  extern virtual function bit parity_inj(upli_parity_e sig, bit en = 1'b1);

  // [callback] Sender: lets the callbacks of the driver invert a parity signal
  extern virtual function void cb_parity(upli_parity_e sig, ref bit invert);

  // [parity] Receiver: parity errors of the current clock, one bit per upli_parity_e.
  //          Implemented by the originator and completer commons.
  extern virtual function upli_parity_vec_t rx_parity_errs();

  // [parity] Receiver: 1 = discard what arrives in this clock (Drop Mode, or a
  //          Control Error in this very clock).
  extern virtual function bit rx_drop();

  // [parity] One clock of the checker: report the errors, enter Drop Mode.
  extern virtual function void handle_parity_errs(upli_parity_vec_t errs, bit report, string who);

  // [parity] signal name as in the spec
  extern static function string parity_name(int sig);

  /**
   * CONSTRUCTURE
   */
  extern function new(ualink_upli_config cfg, uvm_report_object reporter);

  /**
   * reconfigure to reset all the variables of this class when reset asserted.
   */
  extern virtual function void reconfigure (ualink_upli_config re_cfg);

  /**
   * update_on_reset to reset all the variables of this class when reset asserted.
   */
  extern virtual task update_on_reset();

endclass: ualink_upli_common

// ===============================================
function ualink_upli_common::new(ualink_upli_config cfg, uvm_report_object reporter);
  this.cfg = cfg;
endfunction: new

// ===============================================
function void ualink_upli_common::reconfigure(ualink_upli_config re_cfg);

endfunction: reconfigure

// ===============================================
task ualink_upli_common::update_on_reset();

  for (int port_id = 0; port_id < (2**`UPLI_MAX_REQ_PORT_ID_WIDTH); port_id++) begin
    upli_req_channel_credit_pool[port_id] = 0; 
    upli_orig_data_channel_credit_pool[port_id] = 0; 
    upli_wr_rsp_channel_credit_pool[port_id] = 0; 
    upli_rd_rsp_channel_credit_pool[port_id] = 0; 
    for (int vc_num = 0; vc_num < (2**`UPLI_MAX_REQ_VC_WIDTH); vc_num++) begin
      upli_req_channel_credit_vc[port_id][vc_num] = 0;
      upli_orig_data_channel_credit_vc[port_id][vc_num] = 0;
      upli_wr_rsp_channel_credit_vc[port_id][vc_num] = 0;
      upli_rd_rsp_channel_credit_vc[port_id][vc_num] = 0;
    end
  end
    
  upli_req_channel_credit_init_done = 0;
  upli_orig_data_channel_credit_init_done = 0;
  upli_wr_rsp_channel_credit_init_done = 0;
  upli_rd_rsp_channel_credit_init_done = 0;
  // [credit-init] wait for *CreditInitDone again after every reset
  upli_req_channel_credit_init_complete = 0;
  upli_orig_data_channel_credit_init_complete = 0;
  upli_wr_rsp_channel_credit_init_complete = 0;
  upli_rd_rsp_channel_credit_init_complete = 0;
  for (int port_id = 0; port_id < 4; port_id++) begin
    upli_req_channel_credit_init_cnt[port_id] = 0;
    upli_orig_data_channel_credit_init_cnt[port_id] = 0;
    upli_wr_rsp_channel_credit_init_cnt[port_id] = 0;
    upli_rd_rsp_channel_credit_init_cnt[port_id] = 0;
  end
  is_orig_if_handshake_done = 0;
  is_comp_if_handshake_done = 0;
  drop_mode = 0;   // [parity]

endtask: update_on_reset

// ===============================================
// [credit-ret] One port, one cycle: vld=1 when credits are given back,
// pool/vc say which credit type, num = credits-1 (*Num is value+1).
function void ualink_upli_common::next_credit_return(ref int q[$], output bit vld, output bit pool,
                                                     output bit [1:0] vc, output bit [1:0] num);
  int kind;
  int n;
  vld  = 1'b0;
  pool = 1'b0;
  vc   = '0;
  num  = '0;
  if (q.size() == 0) return;
  kind = q[0];
  n    = 1;
  while ((n < 4) && (n < q.size()) && (q[n] == kind)) n++;
  repeat (n) void'(q.pop_front());
  vld  = 1'b1;
  pool = kind[2];      // [credit-init] Pool bit and VC of the beats, see credit_ret_entry()
  vc   = kind[1:0];
  num  = n - 1;
endfunction: next_credit_return

// ===============================================
function int ualink_upli_common::credit_ret_entry(bit pool, bit [1:0] vc);
  return int'({pool, vc});
endfunction: credit_ret_entry

// ===============================================
// [credit-init] A pulse shorter than cfg.credit_init_done_cycles restarts the
// count, so a glitch cannot end the initial credit release early (spec 2.6).
function void ualink_upli_common::update_credit_init(bit [3:0] init_done, ref int cnt[4], ref bit [3:0] complete);
  int need;
  need = (cfg.credit_init_done_cycles < 2) ? 2 : cfg.credit_init_done_cycles;   // spec: more than 1
  for (int p = 0; p < 4; p++) begin
    if (complete[p]) continue;                 // no longer monitored
    if (init_done[p]) cnt[p] = cnt[p] + 1;
    else              cnt[p] = 0;
    if (cnt[p] >= need) complete[p] = 1'b1;
  end
endfunction: update_credit_init

// ===============================================
function bit ualink_upli_common::credit_init_ok(bit [3:0] complete, bit [1:0] port_id);
  return (!cfg.wait_credit_init_done) || complete[port_id];
endfunction: credit_init_ok

// ===============================================
function bit ualink_upli_common::parity_inj(upli_parity_e sig, bit en = 1'b1);
  bit invert;
  if (!en) return 1'b0;
  if (cfg.parity_err_inj[sig] != 0) begin
    cfg.parity_err_inj[sig] = cfg.parity_err_inj[sig] - 1;
    invert = (cfg.parity_err_inj[sig] == 0);
  end
  cb_parity(sig, invert);   // [callback]
  return invert;
endfunction: parity_inj

// ===============================================
function void ualink_upli_common::cb_parity(upli_parity_e sig, ref bit invert);
endfunction: cb_parity

// ===============================================
function upli_parity_vec_t ualink_upli_common::rx_parity_errs();
  return '0;
endfunction: rx_parity_errs

// ===============================================
function bit ualink_upli_common::rx_drop();
  if (!cfg.parity_drop_mode) return 1'b0;
  return drop_mode || ((rx_parity_errs() & ~UPLI_PAR_DATA_MASK) != 0);
endfunction: rx_drop

// ===============================================
// [parity] Runs in the driver and the monitor copy of the common classes; only the
// monitor copy reports (report = 1), so each error is printed once.
function void ualink_upli_common::handle_parity_errs(upli_parity_vec_t errs, bit report, string who);
  string what;
  if (drop_mode || (errs == 0)) return;
  if (report)
    for (int s = 0; s < UPLI_PAR_NUM; s++) begin
      if (!errs[s]) continue;
      if (UPLI_PAR_DATA_MASK[s])     what = "UPLI Data Error, beat passed on as poisoned (*DataError = 1)";
      else if (cfg.parity_drop_mode) what = "UPLI Control Error, Drop Mode until reset";
      else                           what = "UPLI Control Error, only reported (parity_drop_mode = 0)";
      `uvm_error("UPLI_PARITY", $sformatf("%s: %s error at %0t: %s", who, parity_name(s), $time, what))
    end
  if (cfg.parity_drop_mode && ((errs & ~UPLI_PAR_DATA_MASK) != 0)) drop_mode = 1'b1;
endfunction: handle_parity_errs

// ===============================================
function string ualink_upli_common::parity_name(int sig);
  case (sig)
    UPLI_PAR_REQ_VLD:               return "ReqVldParity";
    UPLI_PAR_REQ_ADDR:              return "ReqAddrParity";
    UPLI_PAR_REQ:                   return "ReqParity";
    UPLI_PAR_REQ_CREDIT_VLD:        return "ReqCreditVldParity";
    UPLI_PAR_REQ_CREDIT:            return "ReqCreditParity";
    UPLI_PAR_ORIG_DATA_VLD:         return "OrigDataVldParity";
    UPLI_PAR_ORIG_DATA:             return "OrigDataParity";
    UPLI_PAR_ORIG_DATA_BYTE_EN:     return "OrigDataByteEnParity";
    UPLI_PAR_ORIG_DATA_FIELDS:      return "OrigDataFieldsParity";
    UPLI_PAR_ORIG_DATA_CREDIT_VLD:  return "OrigDataCreditVldParity";
    UPLI_PAR_ORIG_DATA_CREDIT:      return "OrigDataCreditParity";
    UPLI_PAR_WR_RSP_VLD:            return "WrRspVldParity";
    UPLI_PAR_WR_RSP:                return "WrRspParity";
    UPLI_PAR_WR_RSP_CREDIT_VLD:     return "WrRspCreditVldParity";
    UPLI_PAR_WR_RSP_CREDIT:         return "WrRspCreditParity";
    UPLI_PAR_RD_RSP_VLD:            return "RdRspVldParity";
    UPLI_PAR_RD_RSP_DATA:           return "RdRspDataParity";
    UPLI_PAR_RD_RSP:                return "RdRspParity";
    UPLI_PAR_RD_RSP_CREDIT_VLD:     return "RdRspCreditVldParity";
    UPLI_PAR_RD_RSP_CREDIT:         return "RdRspCreditParity";
    default: return $sformatf("parity signal %0d", sig);
  endcase
endfunction: parity_name

`endif // UALINK_UPLI_COMMON_SV
