{
  # The aquarium light hangs off an IKEA TRADFRI control outlet (ZHA, see
  # src/home-assistant.nix) and gets two light periods a day with a midday
  # "siesta" in between. The periods are a `schedule` entity (on inside a
  # block, off outside); one automation mirrors it onto the outlet. It also
  # re-syncs on HA start and when the outlet comes back from `unavailable`, so a
  # restart or power cut during a switch-over never leaves the light wrong.
  systems.tower.modules = [
    (
      { lib, ... }:
      let
        outlet = "switch.ikea_of_sweden_tradfri_control_outlet";
        schedule = "schedule.aquarium_light";
        periods = [
          {
            from = "09:00:00";
            to = "13:00:00";
          }
          {
            from = "16:00:00";
            to = "21:00:00";
          }
        ];
        days = [
          "monday"
          "tuesday"
          "wednesday"
          "thursday"
          "friday"
          "saturday"
          "sunday"
        ];
      in
      {
        services.home-assistant.config = {
          schedule.aquarium_light = {
            name = "Aquarium light";
            icon = "mdi:fishbowl";
          }
          // lib.genAttrs days (_: periods);

          automation = [
            {
              id = "aquarium_light";
              alias = "Aquarium light schedule";
              mode = "restart";
              triggers = [
                {
                  trigger = "state";
                  entity_id = schedule;
                }
                {
                  trigger = "state";
                  entity_id = outlet;
                  from = "unavailable";
                }
                {
                  trigger = "homeassistant";
                  event = "start";
                }
              ];
              actions = [
                {
                  action = "switch.turn_{{ 'on' if is_state('${schedule}', 'on') else 'off' }}";
                  target.entity_id = outlet;
                }
              ];
            }
          ];
        };
      }
    )
  ];
}
