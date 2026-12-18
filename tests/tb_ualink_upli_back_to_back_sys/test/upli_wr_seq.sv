`ifndef UPLI_WR_SEQ_SV
`define UPLI_WR_SEQ_SV

// ----------------------------------------------------------------------------
// upli_wr_seq : one 128-byte Write (2 OrigData beats) on port 0, Pool credit.
// Needs 1 Request credit + 2 OrigData credits.
// ----------------------------------------------------------------------------
class upli_wr_seq extends uvm_sequence #(ualink_upli_orignator_transaction);

  `uvm_object_utils(upli_wr_seq)

  int unsigned num_beats = 2;   // 1..4

  function new(string name = "upli_wr_seq");
    super.new(name);
  endfunction

  virtual task body();
    req = ualink_upli_orignator_transaction::type_id::create("req");
    start_item(req);
    if (!req.randomize() with {
          req_vld                  == 1;
          req_cmd                  == UPLI_CMD_WRITE;
          req_port_id              == 0;
          req_vc                   == 0;
          req_pool                 == 1;
          req_addr[7:0]            == 8'h00;                  // 256-byte aligned
          req_num_beats            == local::num_beats - 1;   // beats = value+1
          req_len                  == local::num_beats*16 - 1; // DWs = value+1
          req_attr                 == 8'h00;
          orig_data_vld            == 1;
          orig_data_port_id        == 0;
          orig_data_vc             == 0;
          orig_data_pool           == 1;
          orig_data_error          == 0;
          orig_data.size()         == local::num_beats;
          orig_data_byte_en.size() == local::num_beats;
          foreach (orig_data_byte_en[i]) orig_data_byte_en[i] == {64{1'b1}};
        })
      `uvm_fatal(get_type_name(), "Randomization of upli_wr_seq request failed")
    finish_item(req);
    `uvm_info(get_type_name(), $sformatf("Queued Write ReqTag=0x%0h ReqAddr=0x%0h, %0d beat(s), beat0=0x%0h",
              req.req_tag, req.req_addr, req.orig_data.size(), req.orig_data[0]), UVM_LOW)
  endtask: body

endclass: upli_wr_seq

`endif // UPLI_WR_SEQ_SV
