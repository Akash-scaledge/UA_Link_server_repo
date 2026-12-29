`ifndef UALINK_DL_LINK_ITEMS_SV
`define UALINK_DL_LINK_ITEMS_SV

// ----------------------------------------------------------------------------
// Small items around the DL link states (spec 6.7.1), Release 2
// ----------------------------------------------------------------------------

// Indication from the RS, or from a model of it
class ualink_dl_rs_item extends uvm_sequence_item;

  ualink_dl_rs_ind_e kind;

  `uvm_object_utils(ualink_dl_rs_item)

  function new(string name = "ualink_dl_rs_item");
    super.new(name);
  endfunction

  virtual function string convert2string();
    return kind.name();
  endfunction

endclass: ualink_dl_rs_item

// One change of the link state
class ualink_dl_link_status extends uvm_sequence_item;

  ualink_dl_state_e       from_state;
  ualink_dl_state_e       to_state;
  ualink_dl_link_reason_e reason;
  int unsigned            n_lost;      // accepted TL Flits dropped with this change

  `uvm_object_utils(ualink_dl_link_status)

  function new(string name = "ualink_dl_link_status");
    super.new(name);
  endfunction

  virtual function string convert2string();
    return $sformatf("%s -> %s, %s", from_state.name(), to_state.name(), reason.name());
  endfunction

endclass: ualink_dl_link_status

// ----------------------------------------------------------------------------
// Tells the transmitter about the next codeword slot. A PL, or a model of it,
// extends this class and assigns the object to ualink_dl_env.slot_info.
// This default counts slots from 0 and never blocks one.
// ----------------------------------------------------------------------------
class ualink_dl_slot_info extends uvm_object;

  int unsigned interleave = 4;     // codewords per FEC interleave group
  int unsigned slot;               // index of the next slot

  `uvm_object_utils(ualink_dl_slot_info)

  function new(string name = "ualink_dl_slot_info");
    super.new(name);
  endfunction

  virtual function void restart();
    slot = 0;
  endfunction

  // Called once for every slot. blocked = 1: the RS uses this codeword itself, for
  // example for an all-Idle codeword (spec 7.3.5), so the DL must not send.
  virtual function void next_slot(output bit blocked, output int unsigned group);
    blocked = 0;
    group   = slot / interleave;
    slot++;
  endfunction

endclass: ualink_dl_slot_info

`endif // UALINK_DL_LINK_ITEMS_SV
