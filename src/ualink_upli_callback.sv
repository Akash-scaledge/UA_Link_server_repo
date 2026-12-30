`ifndef UALINK_UPLI_CALLBACK_SV
`define UALINK_UPLI_CALLBACK_SV

typedef enum {
  UPLI_CREDIT_REQ,          // released by a completer
  UPLI_CREDIT_ORIG_DATA,    // released by a completer
  UPLI_CREDIT_WR_RSP,       // released by an originator
  UPLI_CREDIT_RD_RSP        // released by an originator
} upli_credit_ch_e;

// One OrigData or RdRsp beat before its parity is calculated
class ualink_upli_data_beat;
  bit                                       is_rd_rsp;
  int unsigned                              index;       // 0 = first beat of the burst
  bit [`UPLI_MAX_ORIG_DATA_WIDTH-1:0]       data;
  bit [(`UPLI_MAX_ORIG_DATA_WIDTH/8)-1:0]   byte_en;     // OrigData only
  bit [`UPLI_MAX_ORIG_DATA_OFFSET_WIDTH-1:0] offset;
  bit                                       last;
  bit                                       data_error;
endclass: ualink_upli_data_beat

// One clock of a credit bus before its parity is calculated. num = credits - 1.
class ualink_upli_credit_beat;
  bit [3:0] vld;
  bit [3:0] pool;
  bit [1:0] vc[4];
  bit [1:0] num[4];
endclass: ualink_upli_credit_beat

// ----------------------------------------------------------------------------
// ualink_upli_callback : hooks of the UPLI drivers and monitors. Extend it, override
//   what you need, and add the object to one component:
//
//     ualink_upli_orig_drv_cbs::add(agent.orig_driver,  cb);
//     ualink_upli_comp_drv_cbs::add(agent.comp_driver,  cb);
//     ualink_upli_orig_mon_cbs::add(agent.orig_monitor, cb);
//     ualink_upli_comp_mon_cbs::add(agent.comp_monitor, cb);
//
//   An originator driver sends Requests with OrigData and WrRsp / RdRsp credits. A
//   completer driver sends WrRsp and RdRsp and Request / OrigData credits. The order for
//   one transaction is: pre_queue, (wait for credits), pre_drive, pre_data_beat for each
//   beat, post_drive.
//
//   Parity is calculated after pre_drive, pre_data_beat and pre_credit, so what they
//   change goes out with good parity. Only pre_parity makes parity errors.
// ----------------------------------------------------------------------------
class ualink_upli_callback extends uvm_callback;

  `uvm_object_utils(ualink_upli_callback)

  function new(string name = "ualink_upli_callback");
    super.new(name);
  endfunction

  // ---- driver, sending -------------------------------------------------------
  // Before it waits for credits. The change is sent as if the sequence had asked for it.
  // drop = 1: it is never sent and uses no credit.
  virtual function void pre_queue(uvm_component drv, ualink_upli_transaction xact, ref bit drop);
  endfunction

  // The credits are taken; the signals are driven right after this.
  virtual function void pre_drive(uvm_component drv, ualink_upli_transaction xact);
  endfunction

  virtual function void pre_data_beat(uvm_component drv, ualink_upli_transaction xact, ualink_upli_data_beat beat);
  endfunction

  // For every beat (or credit release) that drives parity signal sig. 1 = invert it.
  virtual function void pre_parity(uvm_component drv, upli_parity_e sig, ref bit invert);
  endfunction

  // Only in clocks in which credits are released
  virtual function void pre_credit(uvm_component drv, upli_credit_ch_e ch, ualink_upli_credit_beat credit);
  endfunction

  // The last beat is on the interface.
  virtual function void post_drive(uvm_component drv, ualink_upli_transaction xact);
  endfunction

  // ---- driver, receiving -----------------------------------------------------
  // A whole Request with its data, or a whole response, before anybody gets it.
  // drop = 1: it is neither passed on nor answered. Its credits are returned anyway.
  virtual function void post_receive(uvm_component drv, ualink_upli_transaction xact, ref bit drop);
  endfunction

  // ---- monitor ---------------------------------------------------------------
  // Before every item of the analysis port. Observe only: scoreboard and log get the
  // same object.
  virtual function void post_monitor(uvm_component mon, ualink_upli_transaction xact);
  endfunction

endclass: ualink_upli_callback

`endif // UALINK_UPLI_CALLBACK_SV
