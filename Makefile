CC = gcc
YACC = bison
LEX = flex
CFLAGS = -Wall -g

all: a9_220101019

a9_220101019: a9_220101019.tab.c lex.yy.c
	$(CC) $(CFLAGS) -o a9_220101019 a9_220101019.tab.c lex.yy.c -lm

a9_220101019.tab.c: a9_220101019.y
	$(YACC) -d a9_220101019.y

lex.yy.c: a9_220101019.l a9_220101019.tab.h
	$(LEX) a9_220101019.l

a9_220101019.tab.h: a9_220101019.y
	$(YACC) -d a9_220101019.y

clean:
	rm -f a9_220101019 a9_220101019.tab.c a9_220101019.tab.h lex.yy.c *.out

test: all
	./a9_220101019 220101019_test1.mc
