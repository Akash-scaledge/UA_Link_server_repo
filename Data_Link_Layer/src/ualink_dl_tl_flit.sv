`ifndef UALINK_DL_TL_FLIT_SV
`define UALINK_DL_TL_FLIT_SV

// ----------------------------------------------------------------------------
// One 64-byte TL Flit as the DL sees it.
// ----------------------------------------------------------------------------
class ualink_dl_tl_flit extends uvm_sequence_item;

  bit [511:0]  data;     // TL sector k in bits [32*k +: 32]
  bit [1:0]    msg;      // {M1, M0}: message indicators, upper and lower half
  bit          err;      // flit is in error; always 0 in Release 1

  int unsigned id;       // running number for debug, not compared

  `uvm_object_utils(ualink_dl_tl_flit)

  function new(string name = "ualink_dl_tl_flit");
    super.new(name);
  endfunction

  virtual function void do_copy(uvm_object rhs);
    ualink_dl_tl_flit r;
    super.do_copy(rhs);
    if (!$cast(r, rhs)) begin
      `uvm_fatal("DL_TL_FLIT", "do_copy: wrong type")
      return;
    end
    data = r.data;
    msg  = r.msg;
    err  = r.err;
    id   = r.id;
  endfunction

  virtual function bit do_compare(uvm_object rhs, uvm_comparer comparer);
    ualink_dl_tl_flit r;
    if (!$cast(r, rhs)) return 0;
    return super.do_compare(rhs, comparer) && data == r.data && msg == r.msg && err == r.err;
  endfunction

  virtual function void do_print(uvm_printer printer);
    super.do_print(printer);
    printer.print_string("tl_flit", convert2string());
  endfunction

  virtual function string convert2string();
    return $sformatf("TL Flit id=%0d msg=%02b err=%0b data=0x%0128h", id, msg, err, data);
  endfunction

endclass: ualink_dl_tl_flit

`endif // UALINK_DL_TL_FLIT_SV
