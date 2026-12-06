; recover 阶段：玩家已持核，守夜人的目标是击杀持核者。
; 目标写成 captured —— 它是 kill_carrier 的效果。
(define (problem midnight_archive_recover_case)
  (:domain midnight_archive_adversaries)
  (:objects vault archive atrium observatory entrance gallery gatehouse - location)
  (:init
    (link vault archive) (link archive vault)
    (link archive atrium) (link atrium archive)
    (link atrium observatory) (link observatory atrium)
    (link atrium entrance) (link entrance atrium)
    (link observatory gallery) (link gallery observatory)
    (link entrance gallery) (link gallery entrance)
    (link gallery gatehouse) (link gatehouse gallery)
    (exit gatehouse) (vault_room vault)
; 位置必须与「玩家沿最短路走到天文室捡核」之后的真实快照一致：
; 盗影按自己的计划走到天文室，守夜人走到了闸门。verify_reference.py 会用
; 推进后的状态与该文件逐原子比对，位置随便写会导致不一致。
    (thief_at observatory) (warden_at gatehouse) (player_at observatory)
    (core_on_floor) (player_has_core) (phase_recover) (exit_unsealed)
    (thief_alive) (warden_not_guarding) (carrier_free)
  )
  (:goal (captured))
)
