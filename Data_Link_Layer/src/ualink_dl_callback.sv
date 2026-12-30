`ifndef UALINK_DL_CALLBACK_SV
`define UALINK_DL_CALLBACK_SV

// ----------------------------------------------------------------------------
// ualink_dl_callback : hooks at the ports of a DL endpoint. Extend it, override what you
//   need, and add the object to an endpoint:
//
//     ualink_dl_cbs::add(dl_a, cb);
//
//   The hooks lie outside of the DL's own checkers: the TX checker sees each DL Flit
//   before pre_send_flit, and the receiver and its checker after pre_receive_flit. So a
//   change here is an error on the line, never a false error of the endpoint.
//   The DL Flits are copies and may be changed. The replay buffer keeps the good one.
// ----------------------------------------------------------------------------
class ualink_dl_callback extends uvm_callback;

  `uvm_object_utils(ualink_dl_callback)

  function new(string name = "ualink_dl_callback");
    super.new(name);
  endfunction

  // A DL Flit with its CRC, on the way to the PL. drop = 1: it is lost.
  virtual function void pre_send_flit(uvm_component dl, ualink_dl_flit flit, ref bit drop);
  endfunction

  // A DL Flit from the PL, before any check. drop = 1: the receiver never sees it.
  virtual function void pre_receive_flit(uvm_component dl, ualink_dl_flit flit, ref bit drop);
  endfunction

  // A TL Flit that the DL gives to the TL. drop = 1: the TL does not get it.
  virtual function void pre_deliver_tl_flit(uvm_component dl, ualink_dl_tl_flit flit, ref bit drop);
  endfunction

  // Release 2 mode: the link state has changed. Observe only.
  virtual function void link_changed(uvm_component dl, ualink_dl_link_status status);
  endfunction

endclass: ualink_dl_callback

`endif // UALINK_DL_CALLBACK_SV
