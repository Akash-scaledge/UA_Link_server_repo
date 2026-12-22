`ifndef UPLI_HNDSHK_SEQ_SV
`define UPLI_HNDSHK_SEQ_SV

// ----------------------------------------------------------------------------
// upli_hndshk_seq
// One 64-byte Read Request on port 0, using a Pool credit.
// The originator driver queues it and puts it on the wire only after
// the connection handshake is complete and a Request credit is available.
// ----------------------------------------------------------------------------
class upli_hndshk_seq extends uvm_sequence #(ualink_upli_orignator_transaction);

  `uvm_object_utils(upli_hndshk_seq)

  function new(string name = "upli_hndshk_seq");
    super.new(name);
  endfunction

  virtual task body();
    req = ualink_upli_orignator_transaction::type_id::create("req");
    start_item(req);
    if (!req.randomize() with {
          req_vld                  == 1;
          req_cmd                  == UPLI_CMD_READ;
          req_port_id              == 0;        // X4_1 bifurcation -> port 0
          req_vc                   == 0;
          req_pool                 == 1;        // Pool credit (released by completer)
          req_addr[5:0]            == 6'd0;     // [spec-fix] one 64-byte block: 1 RdRsp beat, no 256-byte crossing
          req_len                  == 6'd15;    // 16 DW = 64 bytes
          req_num_beats            == 0;        // reads carry no OrigData
          req_attr                 == 8'hFF;    // read byte enables: all
          orig_data_vld            == 0;
          orig_data.size()         == 0;
          orig_data_byte_en.size() == 0;
        })
      `uvm_fatal(get_type_name(), "Randomization of upli_hndshk_seq request failed")
    finish_item(req);
    `uvm_info(get_type_name(), {"Queued Read Request:\n", req.convert2string()}, UVM_MEDIUM)
  endtask: body

endclass: upli_hndshk_seq

`endif // UPLI_HNDSHK_SEQ_SV
