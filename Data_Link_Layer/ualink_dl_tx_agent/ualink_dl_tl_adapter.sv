`ifndef UALINK_DL_TL_ADAPTER_SV
`define UALINK_DL_TL_ADAPTER_SV

// ----------------------------------------------------------------------------
// Converts the items of the existing TL (ualink_tl_transaction, one 64-byte flit
// in data_64B[0]) into ualink_dl_tl_flit. The TL class is only read.
//
// To support another item format, extend this class, override convert() and set
// a factory override. No other DL class has to change.
// ----------------------------------------------------------------------------
class ualink_dl_tl_adapter extends ualink_dl_worker;

  `uvm_component_utils(ualink_dl_tl_adapter)

  uvm_blocking_get_port #(ualink_tl_transaction) in_port;
  uvm_blocking_put_port #(ualink_dl_tl_flit)     out_port;

  // statistics
  int unsigned n_converted;
  int unsigned n_rejected;

  function new(string name = "ualink_dl_tl_adapter", uvm_component parent = null);
    super.new(name, parent);
    in_port  = new("in_port", this);
    out_port = new("out_port", this);
  endfunction

  // Message indicators of the item, {M1, M0}.
  // Release 1 default: 2'b00. Define UALINK_DL_TL_HAS_MSG_IND when the TL class
  // has the field msg_ind, as in the TL FLIT delivery of 23 December 2026.
  virtual function bit [1:0] get_msg(ualink_tl_transaction txn);
`ifdef UALINK_DL_TL_HAS_MSG_IND
    return txn.msg_ind;
`else
    return 2'b00;
`endif
  endfunction

  // Returns 0 when the item is not usable. The error is already reported then.
  virtual function bit convert(ualink_tl_transaction txn, output ualink_dl_tl_flit flit);
    flit = null;
    if (txn == null) begin
      `uvm_error("DL_ADAPT", "null item received from the TL")
      return 0;
    end
    if (txn.data_64B.size() != 1) begin
      `uvm_error("DL_ADAPT", $sformatf("TL item has %0d entries in data_64B, expected 1; item skipped",
                                       txn.data_64B.size()))
      return 0;
    end
    if ($isunknown(txn.data_64B[0]))
      `uvm_error("DL_ADAPT", $sformatf("TL item has X or Z bits, sent as 0: 0x%0128h", txn.data_64B[0]))

    flit      = ualink_dl_tl_flit::type_id::create("flit");
    flit.data = txn.data_64B[0];   // four-state to two-state: X and Z become 0
    flit.msg  = get_msg(txn);
    flit.err  = 1'b0;
    return 1;
  endfunction

  virtual task main_loop();
    ualink_tl_transaction txn;
    ualink_dl_tl_flit     flit;
    forever begin
      in_port.get(txn);
      m_busy = 1;
      if (convert(txn, flit)) begin
        flit.id = n_converted;
        n_converted++;
        out_port.put(flit);
      end
      else n_rejected++;
      m_busy = 0;
    end
  endtask

endclass: ualink_dl_tl_adapter

`endif // UALINK_DL_TL_ADAPTER_SV
