// Test file for 3-address code generation
// Simple variable declarations and arithmetic operations

integer global_var;
float global_float = 3.14;

void main() begin
    integer i = 10;
    integer a[10];
    integer v = 5;
    integer j;
    
    // Simple assignment
    j = i + 1;
    
    // Array access
    a[0] = v;
    
    // While loop with array access
    while (i > 0) begin
        i = i - 1;
        a[i] = i * 2;
    end;
    
    // If-else statement
    if (j > 5) begin
        j = j + 1;
    end else begin
        j = j - 1;
    end;
    
    // For loop
    for (i = 0; i < 10; i = i + 1) begin
        a[i] = i * i;
    end;
    
    // Do-while loop
    do begin
        j = j - 1;
    end while (j > 0);
    
    return;
end
