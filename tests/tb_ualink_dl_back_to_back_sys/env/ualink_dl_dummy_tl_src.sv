`ifndef UALINK_DL_DUMMY_TL_SRC_SV
`define UALINK_DL_DUMMY_TL_SRC_SV

// ----------------------------------------------------------------------------
// Stands in for the TL transmitter: publishes ualink_tl_transaction items on
// flit_ap, as the real TL does, and the flit it expects at the far end on exp_ap.
// ----------------------------------------------------------------------------
class ualink_dl_dummy_tl_src extends uvm_component;

  `uvm_component_utils(ualink_dl_dummy_tl_src)

  uvm_analysis_port #(ualink_tl_transaction) flit_ap;
  uvm_analysis_port #(ualink_dl_tl_flit)     exp_ap;

  ualink_dl_tb_msg_mode_e msg_mode;   // what the adapter in use does

  int unsigned n_sent;

  // Through tl_put_export of a DL in Release 2 mode, with put_dl set: a FLIT waits in
  // put_q until the DL takes it. n_sent counts the FLITs that were taken.
  ualink_dl_env         put_dl;
  ualink_tl_transaction put_q[$];
  ualink_dl_tl_flit     put_exp_q[$];
  int unsigned          n_refused;

  function new(string name = "ualink_dl_dummy_tl_src", uvm_component parent = null);
    super.new(name, parent);
    flit_ap = new("flit_ap", this);
    exp_ap  = new("exp_ap", this);
  endfunction

  virtual function void send(bit [511:0] data);
    ualink_tl_transaction txn = ualink_tl_transaction::type_id::create("txn");
    ualink_dl_tl_flit     exp = ualink_dl_tl_flit::type_id::create("exp");

    txn.data_64B    = new[1];
    txn.data_64B[0] = data;

    exp.data = data;
    case (msg_mode)
      UALINK_DL_TB_MSG_LOWER: exp.msg = 2'b01;
      UALINK_DL_TB_MSG_DATA:  exp.msg = data[1:0];
      default:                exp.msg = 2'b00;
    endcase
    exp.id = n_sent;
    if (put_dl != null) begin
      put_q.push_back(txn);
      put_exp_q.push_back(exp);
      return;
    end
    n_sent++;

    exp_ap.write(exp);
    flit_ap.write(txn);
  endfunction

  // Offers FLITs until the DL refuses one. Called again and again by the test.
  virtual function void offer();
    while (put_q.size() > 0) begin
      if (!put_dl.tl_put_export.try_put(put_q[0])) begin
        n_refused++;
        return;
      end
      exp_ap.write(put_exp_q.pop_front());
      void'(put_q.pop_front());
      n_sent++;
    end
  endfunction

  virtual function void send_random();
    bit [511:0] data;
    for (int k = 0; k < 16; k++) data[32*k +: 32] = $urandom();
    send(data);
  endfunction

  // An item with a wrong number of flits. The DL has to reject it.
  virtual function void send_bad_size(int unsigned size);
    ualink_tl_transaction txn = ualink_tl_transaction::type_id::create("txn");
    txn.data_64B = new[size];
    foreach (txn.data_64B[i]) txn.data_64B[i] = '0;
    flit_ap.write(txn);
  endfunction

endclass: ualink_dl_dummy_tl_src

`endif // UALINK_DL_DUMMY_TL_SRC_SV
