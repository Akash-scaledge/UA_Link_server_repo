`ifndef UPLI_SB_SEQS_SV
`define UPLI_SB_SEQS_SV

// ----------------------------------------------------------------------------
// [upli-sb] upli_sb_rand_seq : random Writes and Reads over a small address
//   window, queued back to back (many outstanding), so the scoreboard sees
//   overlapping writes, partial byte enables and reads of every age.
//   Each request gets its own tag: tag_base, tag_base+1, ... (mod 2048).
//   Port port_id, VC 0 (or random, rand_vc), Pool credit (or random, rand_pool), 64-byte
//   aligned addresses (Reads: dw_rd_pct), 1..4 beats.
//   [spec-fix] No request crosses a 256-byte boundary. base_addr: 256-byte aligned.
//   [ports] region_stride: distance of the 256-byte regions of the window. All Requests to
//   one region must use one port (spec 2.7.9); with 256 * number of ports the sequences of
//   all ports can share one window, see ualink_system_config.route().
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
  bit          rand_pool   = 0;     // [spec-fix] 1 = Pool or VC credit at random, 0 = Pool credit
  int unsigned dw_rd_pct   = 0;     // [spec-fix] % of Reads with any DW address and length in their 256-byte block

  bit [1:0]    port_id       = 0;     // [ports]
  int unsigned region_stride = 256;

  int unsigned n_wr, n_rd;

  function new(string name = "upli_sb_rand_seq");
    super.new(name);
  endfunction

  virtual task body();
    bit          is_wr, partial, pool;
    int unsigned nb, blk, tag, ndw, dw;
    bit [`UPLI_MAX_REQ_ADDR_WIDTH-1:0] addr;
    bit [1:0]    vc;

    for (int k = 0; k < num_txns; k++) begin
      is_wr   = ($urandom_range(99, 0) < wr_pct);
      partial = ($urandom_range(99, 0) < partial_pct);
      nb      = $urandom_range(4, 1);
      if (nb > num_blocks) nb = num_blocks;
      blk     = $urandom_range(num_blocks - nb, 0);
      addr    = base_addr + region_stride * (blk / 4) + 64 * (blk % 4);   // [ports]
      // [spec-fix] move it down so that it ends inside its 256-byte block
      if (addr[7:6] + nb > 4) addr = addr - 64 * (addr[7:6] + nb - 4);
      ndw     = 16 * nb;
      if (!is_wr && ($urandom_range(99, 0) < dw_rd_pct)) begin
        dw        = $urandom_range(63, 0);
        ndw       = $urandom_range(64 - dw, 1);
        addr[7:0] = 4 * dw;
        nb        = (dw + ndw - 1) / 16 - dw / 16 + 1;
      end
      pool    = rand_pool ? $urandom_range(1, 0) : 1;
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
              req_port_id              == local::port_id;
              req_vc                   == local::vc;
              req_pool                 == local::pool;
              req_addr                 == local::addr;
              req_num_beats            == local::nb - 1;
              req_len                  == local::nb*16 - 1;
              req_attr                 == 8'h00;
              orig_data_vld            == 1;
              orig_data_port_id        == local::port_id;
              orig_data_vc             == local::vc;
              orig_data_pool           == local::pool;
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
              req_port_id              == local::port_id;
              req_vc                   == local::vc;
              req_pool                 == local::pool;
              req_addr                 == local::addr;
              req_len                  == local::ndw - 1;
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
