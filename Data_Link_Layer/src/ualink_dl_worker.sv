`ifndef UALINK_DL_WORKER_SV
`define UALINK_DL_WORKER_SV

// ----------------------------------------------------------------------------
// Base of the components that run one endless thread and can be reinitialized
// during a test. The derived class implements main_loop() and clear_state().
//
// ualink_dl_env.reinit() calls stop_thread() on every worker, empties the FIFOs, and
// then calls start_thread(). Neither may be called from inside a worker's own thread.
// ----------------------------------------------------------------------------
virtual class ualink_dl_worker extends uvm_component;

  ualink_dl_config  cfg;

  protected bit     m_busy;     // an item is being processed

  local process     m_thread;
  local event       m_start;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  pure virtual task main_loop();

  virtual function void clear_state();
    m_busy = 0;
  endfunction

  virtual function bit is_idle();
    return !m_busy;
  endfunction

  virtual task run_phase(uvm_phase phase);
    forever begin
      fork
        begin
          m_thread = process::self();
          main_loop();
        end
      join_none
      @(m_start);
    end
  endtask

  virtual function void stop_thread();
    if (m_thread != null) m_thread.kill();
    m_thread = null;
    clear_state();
  endfunction

  virtual function void start_thread();
    -> m_start;
  endfunction

endclass: ualink_dl_worker

`endif // UALINK_DL_WORKER_SV
