`ifndef UPLI_MEM_SEQS_SV
`define UPLI_MEM_SEQS_SV

// ----------------------------------------------------------------------------
// [mem-model] sequences with a chosen address, for write-then-read tests
//   upli_mem_wr_seq : one Write of num_beats x 64 bytes at addr; random data;
//                     partial_be = 1 gives random byte enables (else all 1)
//   upli_mem_rd_seq : one Read of num_beats x 64 bytes at addr
// Port 0, Pool credit. addr should be 64-byte aligned.
// ----------------------------------------------------------------------------
class upli_mem_wr_seq extends uvm_sequence #(ualink_upli_orignator_transaction);

  `uvm_object_utils(upli_mem_wr_seq)

  bit [`UPLI_MAX_REQ_ADDR_WIDTH-1:0] addr;
  int unsigned num_beats  = 1;   // 1..4
  bit          partial_be = 0;

  function new(string name = "upli_mem_wr_seq");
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
          req_addr                 == local::addr;
          req_num_beats            == local::num_beats - 1;
          req_len                  == local::num_beats*16 - 1;
          req_attr                 == 8'h00;
          orig_data_vld            == 1;
          orig_data_port_id        == 0;
          orig_data_vc             == 0;
          orig_data_pool           == 1;
          orig_data_error          == 0;
          orig_data.size()         == local::num_beats;
          orig_data_byte_en.size() == local::num_beats;
          if (!local::partial_be) foreach (orig_data_byte_en[i]) orig_data_byte_en[i] == {64{1'b1}};
        })
      `uvm_fatal(get_type_name(), "Randomization of upli_mem_wr_seq request failed")
    finish_item(req);
  endtask: body

endclass: upli_mem_wr_seq

class upli_mem_rd_seq extends uvm_sequence #(ualink_upli_orignator_transaction);

  `uvm_object_utils(upli_mem_rd_seq)

  bit [`UPLI_MAX_REQ_ADDR_WIDTH-1:0] addr;
  int unsigned num_beats = 1;    // 1..4

  function new(string name = "upli_mem_rd_seq");
    super.new(name);
  endfunction

  virtual task body();
    req = ualink_upli_orignator_transaction::type_id::create("req");
    start_item(req);
    if (!req.randomize() with {
          req_vld                  == 1;
          req_cmd                  == UPLI_CMD_READ;
          req_port_id              == 0;
          req_vc                   == 0;
          req_pool                 == 1;
          req_addr                 == local::addr;
          req_len                  == local::num_beats*16 - 1;
          req_num_beats            == 0;
          req_attr                 == 8'hFF;
          orig_data_vld            == 0;
          orig_data.size()         == 0;
          orig_data_byte_en.size() == 0;
        })
      `uvm_fatal(get_type_name(), "Randomization of upli_mem_rd_seq request failed")
    finish_item(req);
  endtask: body

endclass: upli_mem_rd_seq

`endif // UPLI_MEM_SEQS_SV
