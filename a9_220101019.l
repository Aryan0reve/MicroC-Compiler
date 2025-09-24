%{
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "a9_220101019.h"  // Include the shared header
#include "a9_220101019.tab.h"

extern void yyerror(const char *);
int line_num = 1;
%}

%option noyywrap
%option noinput
%option nounput

DIGIT       [0-9]
NONZERO     [1-9]
LETTER      [a-zA-Z]
ID          [a-zA-Z][a-zA-Z0-9_]*
WHITESPACE  [ \t]+
NEWLINE     \n

%%

"integer"   { return INT; }
"float"     { return FLOAT; }
"char"      { return CHAR; }
"void"      { return VOID; }
"if"        { return IF; }
"else"      { return ELSE; }
"for"       { return FOR; }
"return"    { return RETURN; }
"while"     { return WHILE; }
"do"        { return DO; }
"begin"     { return BEGIN_BLOCK; }
"end"       { return END_BLOCK; }

{ID}        { 
                yylval.str = strdup(yytext);
                return IDENTIFIER; 
            }

{NONZERO}{DIGIT}*     { 
                yylval.num = atoi(yytext); 
                return INTEGER_CONSTANT; 
            }

"0"         { 
                yylval.num = 0; 
                return INTEGER_CONSTANT; 
            }

{DIGIT}+"."{DIGIT}*([eE][+-]?{DIGIT}+)?  { 
                yylval.fnum = atof(yytext); 
                return FLOATING_CONSTANT; 
            }

{DIGIT}*"."{DIGIT}+([eE][+-]?{DIGIT}+)?  { 
                yylval.fnum = atof(yytext); 
                return FLOATING_CONSTANT; 
            }

{DIGIT}+[eE][+-]?{DIGIT}+  { 
                yylval.fnum = atof(yytext); 
                return FLOATING_CONSTANT; 
            }

\'([^'\\\n]|\\['"?\\abfnrtv])\'   { 
                yylval.ch = yytext[1] == '\\' ? yytext[2] : yytext[1]; 
                return CHARACTER_CONSTANT; 
            }

\"([^"\\\n]|\\['"?\\abfnrtv])*\"  { 
                yylval.str = strdup(yytext); 
                return STRING_LITERAL; 
            }

"++"        { return INC_OP; }
"--"        { return DEC_OP; }
"->"        { return PTR_OP; }
"<<"        { return LEFT_OP; }
">>"        { return RIGHT_OP; }
"<="        { return LE_OP; }
">="        { return GE_OP; }
"=="        { return EQ_OP; }
"!="        { return NE_OP; }
"&&"        { return AND_OP; }
"||"        { return OR_OP; }

"+"         { return '+'; }
"-"         { return '-'; }
"*"         { return '*'; }
"/"         { return '/'; }
"%"         { return '%'; }
"="         { return '='; }
"<"         { return '<'; }
">"         { return '>'; }
"!"         { return '!'; }
"&"         { return '&'; }
"|"         { return '|'; }
"^"         { return '^'; }
"?"         { return '?'; }
":"         { return ':'; }
";"         { return ';'; }
","         { return ','; }
"("         { return '('; }
")"         { return ')'; }
"["         { return '['; }
"]"         { return ']'; }
 

"//"[^\n]*      { /* ignore single-line comments */ }
"/*"([^*]|"*"[^/])*"*/"  { 
    /* Count newlines in comment */
    for(int i = 0; i < yyleng; i++) {
        if(yytext[i] == '\n') line_num++;
    }
}

\r          { /* ignore carriage returns */ }
\n          { line_num++; }
{WHITESPACE}    { /* ignore whitespace */ }

.           { 
    fprintf(stderr, "Invalid character: '%c' (0x%02x) at line %d\n", 
            *yytext, (unsigned char)*yytext, line_num);
    yyerror("Invalid character"); 
}

%%
