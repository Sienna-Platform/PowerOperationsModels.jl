# Events

```@meta
CurrentModule = PowerOperationsModels
```

## Event Model & Keys

```@docs
EventModel
EventKey
set_event_model!
get_event_models
supports_events
get_event_type
get_event_condition
get_attribute_device_map
get_time_stamps
get_empty_timeseries_mapping
discover_event_attribute_device_map
```

## Event Conditions & Inputs

```@docs
AbstractEventCondition
ContinuousCondition
PresetTimeCondition
StateVariableValueCondition
DiscreteEventCondition
AbstractConditionInput
StateValueInput
RuntimeStateInput
```

## Event Runtime Helpers & Constants

```@docs
EVENT_PARAMETER_UPDATE_ORDER
event_parameter_keys
outage_occurred
time_to_recover
countdown_steps
advance_countdown
countdown_trajectory
availability_from_countdown
availability_trajectory
outage_power_offset
event_step_values
required_inputs
is_triggered
```
