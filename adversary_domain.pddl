(define (domain midnight_archive_adversaries)
  (:requirements :strips :typing)

  (:types location)

  ; ---------------------------------------------------------------------------
  ; 谓词
  ;
  ;   世界结构   link / exit / vault_room
  ;   位置       thief_at / warden_at / player_at / core_at
  ;   星核归属   thief_holds_core / player_has_core / core_on_floor
  ;              / core_secured / core_recovered
  ;   阶段       phase_race / phase_recover
  ;   闸门       exit_unsealed（闸门初始就是 locked，开锁后变 open，两者同义）
  ;   对手状态   thief_alive / thief_killed / thief_weary
  ;              warden_at_gate / warden_guarding
  ;   玩家状态   carrier_free（还没被缠住过这一局）
  ;   结局       captured
  ;
  ;  核心不变量：星核永远恰属于一处（地上某房 / 盗影手 / 玩家背包 / 已入库）。
  ;  所有动作的效果都必须保持它 —— 加一个归属原子时，必删掉旧的那个。
  ;
  ;  另一条不变量：对手的两种「停摆」互不相同，也各有自己的原子 ——
  ;  thief_weary 是缠完人自己没力气（2 回合），thief_killed 是出局（永久）。
  ;  合并成一个原子会让「缠住后虚弱」和「被守夜人干掉」在状态上无法区分，
  ;  而这两件事对玩家的意义完全不同。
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
    (core_on_floor)
    (core_secured)
    (core_recovered)
    (phase_race)
    (phase_recover)
    (exit_unsealed)
    (thief_alive)
    (thief_killed)
    (thief_weary)
    (warden_at_gate)
    (warden_guarding)
    (warden_not_guarding)
    (carrier_free)
    (captured)
  )

  ; ---------------------------------------------------------------------------
  ; 1-2. 移动 —— 两个对手各一条，彼此不阻塞
  ; ---------------------------------------------------------------------------

  ;; 已出局的盗影不能再动（thief_alive 是它的存活前提）。
  (:action move_thief
    :parameters (?from ?to - location)
    :precondition (and (thief_alive) (thief_at ?from) (link ?from ?to))
    :effect (and (not (thief_at ?from)) (thief_at ?to))
  )

  ;; warden_at_gate 不在效果里维护：它由脚本层每次按「守夜人是否站在闸门」
  ;; 重新推导。放进效果会让「走过去」和「离开闸门」成为两件事，
  ;; 缓存计划的首步因此频繁失效，日志里刷出 invalid_action + replan。
  (:action move_warden
    :parameters (?from ?to - location)
    :precondition (and (warden_at ?from) (link ?from ?to))
    :effect (and (not (warden_at ?from)) (warden_at ?to))
  )

  ; ---------------------------------------------------------------------------
  ; 3-4. 盗影（race 阶段）：抢核 -> 入库
  ; ---------------------------------------------------------------------------

  ;; 在星核所在的房间把它拿走。前提里的 phase_race 意味着
  ;; 「玩家还没拿到核」—— 一旦玩家下手，阶段就翻成 recover，此动作作废。
  (:action take_core
    :parameters (?loc - location)
    :precondition (and (phase_race) (thief_alive) (thief_at ?loc)
                       (core_at ?loc) (core_on_floor))
    :effect (and (not (core_at ?loc)) (not (core_on_floor))
                 (thief_holds_core))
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
  ; 5. 盗影（recover 阶段）：贴身缠住玩家
  ; ---------------------------------------------------------------------------

  ;; 玩家先拿到核之后，盗影唯一的手段是贴上去缠住他。
  ;; 条件与代码一致（npc_v2:note_player_command/1）：玩家持核、与盗影同室，
  ;; 且这一回合做了「不移动」的事（take / use / unlock / wait），
  ;; 捡起星核的那一回合除外。domain 里只表达「同室 + 持核 + 还没缠过」，
  ;; 「这一回合做了什么」是回合内的动作，STRIPS 表达不了，由脚本层判。
  ;;
  ;; carrier_free 被删掉 —— 这一手一局只能生效一次。
  ;; 效果里同时落 thief_weary：缠住你之后它自己也没力气了，两个回合动不了。
  (:action grapple_player
    :parameters (?loc - location)
    :precondition (and (phase_recover) (thief_alive) (thief_at ?loc)
                       (player_at ?loc) (player_has_core) (carrier_free))
    :effect (and (not (carrier_free)) (thief_weary))
  )

  ; ---------------------------------------------------------------------------
  ; 6. 守夜人：星核还在地上时，回闸门驻守
  ; ---------------------------------------------------------------------------

  ;; 它的岗位是闸门，不是「谁近就打谁」。星核一旦被谁拿走，这条就作废，
  ;; 改走第 8 条（追持核的人）。
  ;; 已经在闸门就不再排这一步，省掉一条没有信息量的「已到达目标」。
  (:action guard_gate
    :parameters (?loc - location)
    :precondition (and (core_on_floor) (warden_at ?loc) (exit ?loc))
    ; 效果留空：guard_gate 是「原地不动」，没有状态可改。
    ; warden_at_gate 由快照推导，不进效果，否则与推导结果冲突。
    :effect (and)
  )

  ; ---------------------------------------------------------------------------
  ; 7. 守夜人：击杀盗影后就地驻守 3 回合，看住赃物
  ; ---------------------------------------------------------------------------

  ;; 不带参数：它倒在哪间房，就在哪间房守住。把它写成 (?loc) 形式没有意义，
  ;; 因为 ?loc 只能由前置推出、效果里也用不到，纯粹是给接地器添自由度。
  ;; 驻守三个回合是节奏，不是世界状态，所以效果只落一个 warden_guarding，
  ;; 什么时候解除由脚本层的计数器决定（npc_v2:start_guarding_/0）。
  ;; 前置里用 warden_not_guarding 而不是 (not (warden_guarding))：
  ;; pyperplan 不接受前置条件里的 not（实测报 'unknown predicate not'），
  ;; 所以「还没在驻守」必须是一个独立的 0 元原子，与 warden_guarding 成对。
  (:action guard_core
    :parameters ()
    :precondition (and (thief_killed) (core_on_floor) (warden_not_guarding))
    :effect (and (warden_guarding) (not (warden_not_guarding)))
  )

  ; ---------------------------------------------------------------------------
  ; 8. 守夜人：与持核的玩家同处一室 -> 击杀
  ; ---------------------------------------------------------------------------

  ;; 收网。只要「同室 + 他拿着核」，不需要任何前置标记 ——
  ;; 守夜人不区分身份，也不等谁给它授权（docs/rules.md §3）。
  ;; 效果里同时落 core_recovered：星核被收走，玩家再也拿不回来。
  ;;
  ;; 注意这里**没有**封门动作。闸门在开局就是锁着的，玩家用黄铜钥匙开锁，
  ;; 守夜人全程不碰那扇门 —— 它的职责只有「抓到拿核的人」。
  (:action kill_carrier
    :parameters (?loc - location)
    :precondition (and (phase_recover) (warden_at ?loc) (player_at ?loc)
                       (player_has_core))
    :effect (and (not (player_has_core)) (captured) (core_recovered))
  )

  ; ---------------------------------------------------------------------------
  ; 9. 守夜人：击杀持核的盗影（夺回星核）
  ; ---------------------------------------------------------------------------

  ;; 与第 8 条对称：同室 + 对方拿着核，就收掉。区别是结果 ——
  ;; 盗影出局、星核掉在原地（core_on_floor 重新成立），玩家还能再去捡。
  (:action kill_thief
    :parameters (?loc - location)
    :precondition (and (thief_alive) (thief_holds_core)
                       (thief_at ?loc) (warden_at ?loc))
    :effect (and (not (thief_holds_core)) (not (thief_alive))
                 (thief_killed) (core_at ?loc) (core_on_floor))
  )
)
