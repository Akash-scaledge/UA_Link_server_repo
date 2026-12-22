`ifndef UPLI_SB_SEQS_SV
`define UPLI_SB_SEQS_SV

// ----------------------------------------------------------------------------
// [upli-sb] upli_sb_rand_seq : random Writes and Reads over a small address
//   window, queued back to back (many outstanding), so the scoreboard sees
//   overlapping writes, partial byte enables and reads of every age.
//   Each request gets its own tag: tag_base, tag_base+1, ... (mod 2048).
//   Port 0, VC 0 (or random, rand_vc), Pool credit, 64-byte aligned addresses, 1..4 beats.
// ----------------------------------------------------------------------------
class upli_sb_rand_seq extends uvm_sequence #(ualink_upli_orignator_transaction);

  `uvm_object_utils(upli_sb_rand_seq)

  int unsigned num_txns    = 64;
  bit [63:0]   base_addr   = 64'h0000_2000_0000;
  int unsigned num_blocks  = 16;    // window = num_blocks x 64 bytes
  int unsigned wr_pct      = 50;    // % of requests that are Writes
  int unsigned partial_pct = 50;    // % of Writes with random byte enables
  int unsigned tag_base    = 0;
  bit          rand_vc     = 0;     // [credit-init] 1 = random ReqVC per request, 0 = VC 0

  int unsigned n_wr, n_rd;

  function new(string name = "upli_sb_rand_seq");
    super.new(name);
  endfunction

  virtual task body();
    bit          is_wr, partial;
    int unsigned nb, blk, tag;
    bit [`UPLI_MAX_REQ_ADDR_WIDTH-1:0] addr;
    bit [1:0]    vc;

    for (int k = 0; k < num_txns; k++) begin
      is_wr   = ($urandom_range(99, 0) < wr_pct);
      partial = ($urandom_range(99, 0) < partial_pct);
      nb      = $urandom_range(4, 1);
      if (nb > num_blocks) nb = num_blocks;
      blk     = $urandom_range(num_blocks - nb, 0);
      addr    = base_addr + 64 * blk;
      vc      = rand_vc ? $urandom_range(3, 0) : 0;
      tag     = (tag_base + k) % (2 ** `UPLI_MAX_REQ_TAG_WIDTH);

      req = ualink_upli_orignator_transaction::type_id::create($sformatf("req_%0d", k));
      start_item(req);
      if (is_wr) begin
        n_wr++;
        if (!req.randomize() with {
              req_vld                  == 1;
              req_cmd                  == UPLI_CMD_WRITE;
              req_tag                  == local::tag;
              req_port_id              == 0;
              req_vc                   == local::vc;
              req_pool                 == 1;
              req_addr                 == local::addr;
              req_num_beats            == local::nb - 1;
              req_len                  == local::nb*16 - 1;
              req_attr                 == 8'h00;
              orig_data_vld            == 1;
              orig_data_port_id        == 0;
              orig_data_vc             == local::vc;
              orig_data_pool           == 1;
              orig_data_error          == 0;
              orig_data.size()         == local::nb;
              orig_data_byte_en.size() == local::nb;
              if (!local::partial) foreach (orig_data_byte_en[i]) orig_data_byte_en[i] == {64{1'b1}};
            })
          `uvm_fatal(get_type_name(), "Randomization of a Write failed")
      end else begin
        n_rd++;
        if (!req.randomize() with {
              req_vld                  == 1;
              req_cmd                  == UPLI_CMD_READ;
              req_tag                  == local::tag;
              req_port_id              == 0;
              req_vc                   == local::vc;
              req_pool                 == 1;
              req_addr                 == local::addr;
              req_len                  == local::nb*16 - 1;
              req_num_beats            == 0;
              req_attr                 == 8'hFF;
              orig_data_vld            == 0;
              orig_data.size()         == 0;
              orig_data_byte_en.size() == 0;
            })
          `uvm_fatal(get_type_name(), "Randomization of a Read failed")
      end
      finish_item(req);
      `uvm_info(get_type_name(), $sformatf("Queued %s Tag=0x%03h Addr=0x%0h %0d beat(s)%s",
                is_wr ? "Write" : "Read ", tag, addr, nb, (is_wr && partial) ? " partial BE" : ""), UVM_MEDIUM)
    end
  endtask: body

endclass: upli_sb_rand_seq

`endif // UPLI_SB_SEQS_SV
