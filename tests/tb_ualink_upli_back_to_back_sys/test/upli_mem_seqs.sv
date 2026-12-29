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

  // [hex-data] 1: write the words below, repeating, instead of random data.
  // Each beat and each Write starts one word later than the one before, so
  // swapped beats and bytes that should have kept their old value still show up.
  bit              hex_data = 0;
  bit [31:0]       hex_words[5] = '{32'hDEADBEEF, 32'h00C0FFEE, 32'h0BADBEEF, 32'hCAFEBABE, 32'hFEEDFACE};
  static int unsigned hex_start = 0;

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
    if (hex_data) begin                     // [hex-data] replace the random data
      foreach (req.orig_data[b])
        for (int i = 0; i < 16; i++)
          req.orig_data[b][32*i +: 32] = hex_words[(hex_start + 16*b + i) % 5];
      hex_start = (hex_start + 1) % 5;
    end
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
