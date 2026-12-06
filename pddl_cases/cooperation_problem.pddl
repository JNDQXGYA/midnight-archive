; 协作用例：盗影缠住持核的玩家（grapple_player），守夜人再击杀他（kill_carrier）。
;
; 目标同时写 thief_weary 与 captured —— 前者是 grapple_player 的效果，
; 后者是 kill_carrier 的效果。一条计划里必须出现两类动作，
; 且分属两个不同的执行者，这就是「协作」的可验证形式。
(define (problem midnight_archive_cooperation_case)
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
    (thief_at gallery) (warden_at vault) (player_at observatory)
    (player_has_core) (phase_recover) (exit_unsealed)
    (thief_alive) (warden_not_guarding) (carrier_free)
  )
  (:goal (and (thief_weary) (captured)))
)
