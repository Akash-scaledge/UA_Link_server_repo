`ifndef UALINK_TL_CALLBACK_SV
`define UALINK_TL_CALLBACK_SV

// ----------------------------------------------------------------------------
// ualink_tl_callback : hooks of the TL transactors. Extend it, override what you need,
//   and add the object to one side of one TL:
//
//     ualink_tl_tx_cbs::add(tl_env.tl_core.tx_transactor, cb);
//     ualink_tl_rx_cbs::add(tl_env.tl_core.rx_transactor, cb);
//
//   Sending:   pre_send_packet, (wait for TL credits), pre_encode, pre_send_flit for each
//              FLIT, post_send_packet. FLITs with only credits or messages of flow control
//              have nothing but pre_send_flit.
//   Receiving: pre_receive_flit, post_receive_packet
//   All of this is above the DL, so the DL carries a changed FLIT like any other.
// ----------------------------------------------------------------------------
class ualink_tl_callback extends uvm_callback;

  `uvm_object_utils(ualink_tl_callback)

  function new(string name = "ualink_tl_callback");
    super.new(name);
  endfunction

  // drop = 1: never sent, uses no credit
  virtual function void pre_send_packet(uvm_component tx, ualink_tl_packet p, ref bit drop);
  endfunction

  // The credits are taken; the packet is encoded right after this.
  virtual function void pre_encode(uvm_component tx, ualink_tl_packet p);
  endfunction

  // drop = 1: this FLIT is lost
  virtual function void pre_send_flit(uvm_component tx, ualink_tl_transaction flit, ref bit drop);
  endfunction

  virtual function void post_send_packet(uvm_component tx, ualink_tl_packet p, int unsigned n_flits);
  endfunction

  // flit is a copy, before any check. drop = 1: the receiver never sees it.
  virtual function void pre_receive_flit(uvm_component rx, ualink_tl_transaction flit, ref bit drop);
  endfunction

  // drop = 1: not passed on to the UPLI side; its TL credits are never returned
  virtual function void post_receive_packet(uvm_component rx, ualink_tl_packet p, ref bit drop);
  endfunction

endclass: ualink_tl_callback

`endif // UALINK_TL_CALLBACK_SV
