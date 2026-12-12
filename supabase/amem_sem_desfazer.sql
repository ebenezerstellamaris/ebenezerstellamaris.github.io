-- Amém do versículo do dia não se desfaz (o dia fica concluído)
revoke delete on public.versiculo_amem from authenticated;
select 'ok' as amem_sem_desfazer;
