(define (domain midnight_archive_adversaries)
  (:requirements :strips :typing)

  (:types location)

  ; ---------------------------------------------------------------------------
  ; 谓词
  ;
  ;   世界结构   link / exit / vault_room
  ;   位置       thief_at / warden_at / player_at / core_at
  ;   星核归属   thief_holds_core / player_has_core / core_secured / core_recovered
  ;   阶段       phase_race / phase_recover
  ;   闸门       exit_unsealed（闸门初始就是 locked，开锁后变 open，两者同义）
  ;   追踪       carrier_unmarked / carrier_marked
  ;   结局       captured
  ;
  ;  核心不变量：星核永远恰属于一处（地上某房 / 盗影手 / 玩家背包 / 已入库）。
  ;  所有动作的效果都必须保持它 —— 加一个归属原子时，必删掉旧的那个。
  ; ---------------------------------------------------------------------------

  (:predicates
    (link ?from ?to - location)
    (exit ?place - location)
    (vault_room ?place - location)
    (thief_at ?place - location)
    (warden_at ?place - location)
    (player_at ?place - location)
    (core_at ?place - location)
    (thief_holds_core)
    (player_has_core)
    (core_secured)
    (core_recovered)
    (phase_race)
    (phase_recover)
    (exit_unsealed)
    (carrier_unmarked)
    (carrier_marked)
    (captured)
  )

  ; ---------------------------------------------------------------------------
  ; 1. 移动 —— 两个对手各一条，彼此不阻塞
  ; ---------------------------------------------------------------------------

  (:action move_thief
    :parameters (?from ?to - location)
    :precondition (and (thief_at ?from) (link ?from ?to))
    :effect (and (not (thief_at ?from)) (thief_at ?to))
  )

  (:action move_warden
    :parameters (?from ?to - location)
    :precondition (and (warden_at ?from) (link ?from ?to))
    :effect (and (not (warden_at ?from)) (warden_at ?to))
  )

  ; ---------------------------------------------------------------------------
  ; 2. 盗影（race 阶段）：抢核 -> 入库
  ; ---------------------------------------------------------------------------

  ;; 在星核所在的房间把它拿走。前提里的 phase_race 意味着
  ;; 「玩家还没拿到核」—— 一旦玩家下手，阶段就翻成 recover，此动作作废。
  (:action take_core
    :parameters (?loc - location)
    :precondition (and (phase_race) (thief_at ?loc) (core_at ?loc))
    :effect (and (not (core_at ?loc)) (thief_holds_core))
  )

  ;; 持核走进库房即入库，玩家判负。
  ;; 动作本身不检查「停够一回合」——那是游戏循环的节奏，不是世界状态。
  (:action secure_core
    :parameters (?loc - location)
    :precondition (and (phase_race) (thief_at ?loc) (thief_holds_core)
                       (vault_room ?loc))
    :effect (and (not (thief_holds_core)) (core_secured))
  )

  ; ---------------------------------------------------------------------------
  ; 3. 盗影（recover 阶段）：贴身缠住玩家
  ; ---------------------------------------------------------------------------

  ;; 玩家先拿到核之后，盗影的唯一手段是在同室时贴上去。
  ;; 效果里的 carrier_marked 是整条协作链的开关：
  ;; 它是 capture_carrier 的硬前提，而只有盗影能产生它。
  ;; carrier_unmarked 同时被删掉 —— 这一手因此每局只能成功一次，
  ;; 「每局只有一次」这条规则不需要额外的计数器，domain 自己就表达了。
  (:action mark_carrier
    :parameters (?loc - location)
    :precondition (and (phase_recover) (thief_at ?loc) (player_at ?loc)
                       (player_has_core) (carrier_unmarked))
    :effect (and (not (carrier_unmarked)) (carrier_marked))
  )

  ; ---------------------------------------------------------------------------
  ; 4. 守夜人（recover 阶段）：收网
  ; ---------------------------------------------------------------------------

  ;; 收网。前提里只要 carrier_marked —— 被标记就是被通缉，守夜人慢一步也在。
  ;; 效果里同时落 core_recovered：星核被守夜人收回去了，玩家再也拿不回来。
  ;;
  ;; 注意这里**没有**封门动作。闸门在开局就是锁着的，玩家用黄铜钥匙开锁，
  ;; 守夜人全程不碰那扇门 —— 它的职责只有「抓到拿核的人」。
  (:action capture_carrier
    :parameters (?loc - location)
    :precondition (and (phase_recover) (warden_at ?loc) (player_at ?loc)
                       (player_has_core) (carrier_marked))
    :effect (and (not (player_has_core)) (captured) (core_recovered))
  )
)
