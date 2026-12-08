-- As Michael asked on 8 December 2026: table 20 keeps its name, Bridesmaid & Groomsmen, and the pages show the word
-- Reserved where its number would be (the room map, the table buttons and the gate). This puts back the name that
-- 2026-12-08-reserved-and-swap-4-17.sql changed to Reserved by mistake. No seat or code changes. It runs once.

update dinner_tables set name='Bridesmaid & Groomsmen' where name='Reserved';
