`ifndef UALINK_DL_TB_ADAPTERS_SV
`define UALINK_DL_TB_ADAPTERS_SV

// The present ualink_tl_transaction has no message indicators. These adapters
// create some, so that the message bits of the segment header can be tested.
// They also show how convert() and get_msg() are replaced by a factory override.

typedef enum {
  UALINK_DL_TB_MSG_NONE,     // standard adapter
  UALINK_DL_TB_MSG_LOWER,    // M0 = 1, M1 = 0
  UALINK_DL_TB_MSG_DATA      // {M1, M0} = data[1:0]
} ualink_dl_tb_msg_mode_e;

class ualink_dl_tb_lower_msg_adapter extends ualink_dl_tl_adapter;
  `uvm_component_utils(ualink_dl_tb_lower_msg_adapter)

  function new(string name = "ualink_dl_tb_lower_msg_adapter", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function bit [1:0] get_msg(ualink_tl_transaction txn);
    return 2'b01;
  endfunction
endclass: ualink_dl_tb_lower_msg_adapter

class ualink_dl_tb_data_msg_adapter extends ualink_dl_tl_adapter;
  `uvm_component_utils(ualink_dl_tb_data_msg_adapter)

  function new(string name = "ualink_dl_tb_data_msg_adapter", uvm_component parent = null);
    super.new(name, parent);
  endfunction

  virtual function bit [1:0] get_msg(ualink_tl_transaction txn);
    return txn.data_64B[0][1:0];
  endfunction
endclass: ualink_dl_tb_data_msg_adapter

`endif // UALINK_DL_TB_ADAPTERS_SV
