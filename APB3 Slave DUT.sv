module apb_slave #(
    parameter int ADDR_WIDTH  = 32,
    parameter int DATA_WIDTH  = 32,
    parameter int MEM_DEPTH   = 256,
    parameter int WAIT_CYCLES = 2
)(
    // Clock and Reset
    input  logic                  PCLK,
    input  logic                  PRESETn,

    // APB Control Signals
    input  logic                  PSEL,
    input  logic                  PENABLE,
    input  logic                  PWRITE,

    // APB Address and Data Signals
    input  logic [ADDR_WIDTH-1:0] PADDR,
    input  logic [DATA_WIDTH-1:0] PWDATA,
    output logic [DATA_WIDTH-1:0] PRDATA,

    // APB Response Signals
    output logic                  PREADY,
    output logic                  PSLVERR
);

    //================================================
    // 1. Local Parameters
    //================================================

    localparam int BYTES_PER_WORD = DATA_WIDTH / 8;
    localparam int ADDR_LSB       = $clog2(BYTES_PER_WORD);
    localparam int IDX_WIDTH      = $clog2(MEM_DEPTH);

    localparam int COUNT_WIDTH =
        (WAIT_CYCLES < 1) ? 1 : $clog2(WAIT_CYCLES + 1);

    localparam logic [ADDR_WIDTH:0] MEM_BYTES_LIMIT =
        (ADDR_WIDTH+1)'(MEM_DEPTH * BYTES_PER_WORD);

    //================================================
    // 2. Memory
    //================================================

    logic [DATA_WIDTH-1:0] mem [0:MEM_DEPTH-1];

    //================================================
    // 3. FSM Declaration
    //================================================

    typedef enum logic [1:0] {
        IDLE,
        SETUP,
        ACCESS
    } state_t;

    state_t state, next_state;

    //================================================
    // 4. Internal Transaction Registers
    //================================================

    logic [ADDR_WIDTH-1:0] addr_reg;
    logic [DATA_WIDTH-1:0] wdata_reg;

    logic [IDX_WIDTH-1:0] word_addr_reg;

    logic write_reg;
    logic addr_valid;
    logic addr_valid_reg;

    logic [COUNT_WIDTH-1:0] wait_count;

    //================================================
    // 5. Address Validation
    //================================================

    always_comb begin

        addr_valid = 1'b0;

        if ((PADDR % BYTES_PER_WORD) == 0 &&
            ({1'b0, PADDR} < MEM_BYTES_LIMIT)) begin

            addr_valid = 1'b1;

        end

    end

    //================================================
    // 6. FSM Sequential Logic
    //================================================

    always_ff @(posedge PCLK or negedge PRESETn) begin

        if (!PRESETn) begin

            state          <= IDLE;

            addr_reg       <= '0;
            wdata_reg      <= '0;
            word_addr_reg  <= '0;

            write_reg      <= 1'b0;
            addr_valid_reg <= 1'b0;

            wait_count     <= '0;

        end

        else begin

            state <= next_state;

            case (state)

                IDLE: begin

                    wait_count <= '0;

                    // Capture transaction during SETUP
                    if (PSEL && !PENABLE) begin

                        addr_reg       <= PADDR;
                        wdata_reg      <= PWDATA;
                        write_reg      <= PWRITE;
                        addr_valid_reg <= addr_valid;

                        if (addr_valid) begin
                            word_addr_reg <=
                                IDX_WIDTH'(PADDR / BYTES_PER_WORD);
                        end

                        wait_count <= COUNT_WIDTH'(WAIT_CYCLES);

                    end

                end

                SETUP: begin
                    // SETUP phase occupies one APB clock cycle
                end

                ACCESS: begin

                    // Count down wait states
                    if (PSEL && PENABLE && wait_count != 0) begin

                        wait_count <= wait_count - 1'b1;

                    end

                end

                default: begin

                    wait_count <= '0;

                end

            endcase

        end

    end

    //================================================
    // 7. FSM Combinational Logic
    //================================================

    always_comb begin

        next_state = state;

        case (state)

            IDLE: begin

                if (PSEL && !PENABLE)
                    next_state = SETUP;

            end

            SETUP: begin

                next_state = ACCESS;

            end

            ACCESS: begin

                if (PREADY && PSEL && PENABLE)
                    next_state = IDLE;

            end

            default: begin

                next_state = IDLE;

            end

        endcase

    end

    //================================================
    // 8. APB Read and Response Logic
    //================================================

    always_comb begin

        PREADY  = 1'b0;
        PSLVERR = 1'b0;
        PRDATA  = '0;

        if (state == ACCESS && PSEL && PENABLE) begin

            if (wait_count == 0) begin

                PREADY = 1'b1;

                if (!addr_valid_reg)
                    PSLVERR = 1'b1;

            end

            // Read data from memory
            if (!write_reg && addr_valid_reg) begin

                PRDATA = mem[word_addr_reg];

            end

        end

    end

    //================================================
    // 9. APB Write Logic
    //================================================

    always_ff @(posedge PCLK or negedge PRESETn) begin

        if (!PRESETn) begin

            for (int i = 0; i < MEM_DEPTH; i++) begin

                mem[i] <= '0;

            end

        end

        else if (state == ACCESS &&
                 PSEL &&
                 PENABLE &&
                 PREADY &&
                 write_reg &&
                 addr_valid_reg) begin

            mem[word_addr_reg] <= wdata_reg;

        end

    end

    //================================================
    // 10. Parameter Validation
    //================================================

    initial begin

        if (MEM_DEPTH < 2 ||
            (MEM_DEPTH & (MEM_DEPTH - 1)) != 0)

            $fatal(1, "MEM_DEPTH must be a power of 2");

        if (DATA_WIDTH < 8 ||
            (DATA_WIDTH % 8) != 0 ||
            ((BYTES_PER_WORD & (BYTES_PER_WORD - 1)) != 0))

            $fatal(1, "DATA_WIDTH must be a power-of-two number of bytes");

        if (ADDR_WIDTH <= ADDR_LSB + IDX_WIDTH)

            $fatal(1, "ADDR_WIDTH must provide address range bits");

        if (WAIT_CYCLES < 0)

            $fatal(1, "WAIT_CYCLES cannot be negative");

    end

endmodule
