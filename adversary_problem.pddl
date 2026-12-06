; 默认开局问题（race 阶段）。
; 目标只写 core_secured：盗影把星核送进库房即玩家判负。
; 守夜人的「去闸门驻守」是它的岗位，不是胜利条件 —— 早先把
; (warden_at gatehouse) 写进目标，导致目标依赖它的走位，语义是错的。
(define (problem midnight_archive_default)
  (:domain midnight_archive_adversaries)
  (:objects
    vault archive atrium observatory entrance gallery gatehouse - location
  )
  (:init
    (link vault archive) (link archive vault)
    (link archive atrium) (link atrium archive)
    (link atrium observatory) (link observatory atrium)
    (link atrium entrance) (link entrance atrium)
    (link observatory gallery) (link gallery observatory)
    (link entrance gallery) (link gallery entrance)
    (link gallery gatehouse) (link gatehouse gallery)
    (exit gatehouse)
    (vault_room vault)
    (thief_at vault)
    (warden_at archive)
    (player_at entrance)
    (core_at observatory)
    (core_on_floor)
    (phase_race)
    (exit_unsealed)
    (thief_alive)
    (warden_not_guarding)
    (carrier_free)
  )
  (:goal (core_secured))
)
