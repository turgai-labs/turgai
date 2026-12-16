# The live connection

One WebSocket per app: the conversation it shows, and what changes for the person, pushed.

## Overview

A client opens one WebSocket, `GET /api/v1/live`, on behalf of whoever's signed in. Over it, the
client sends ``LiveCommand``s and receives ``LiveEvent``s, each JSON with a `type`.

### The conversations it shows

A conversation is a topic like any other: ``LiveTopic/conversation(space:id:)``, joined as it's
opened. Its join is answered with what it is now, `conversation`: a ``ConversationShown``, who's in
it and what's been said in it. Then what happens in it, as it happens: `message` once something is
said, `writing` while a message is made, `withdrawn` when one won't come, `participant.joined` and
`participant.left` as someone comes and goes, `seen`, `settled`, and `status`, what someone in it is
doing now, which is never kept. A bot's tool calls aren't among them: a turn's steps are read over
HTTP, as one is asked for (<doc:TheAPI>).

``LiveCommand/message(_:in:)`` says something in one; ``LiveCommand/writing(_:in:)`` sends what's
being made as it's made, such as speech; ``LiveCommand/status(_:in:)`` says what the person is doing
in it, such as typing.

### Asking, and topics

``LiveCommand/push(ref:ask:)`` asks something, a ``LiveRequest``, and is answered by a `reply`
carrying the same ``LiveRequestID``: archiving a space, leaving or deleting a conversation, stopping the
reply a conversation is working on, changing a schedule, pressing a page's button, and joining or
leaving a ``LiveTopic``.

A topic's join is answered with what it is now (``LiveResponse/joined(_:)``), the conversation's as
well; each change follows as it comes, while it's joined.
Joined again, it's answered again; it's left once every join of it is left. Joined again on a new
connection, its answer is heard as its other events are:

- ``LiveTopic/spaces``: the spaces the person is in (`spaces`), then each change (`space.joined`,
  `space.listed` when it's renamed, archived, or what they may do changes, `space.left`);
- ``LiveTopic/conversations``: the person's conversations, the one something was last said in
  first (`conversations`), then each change (`conversation.joined`, `conversation.said`,
  `conversation.titled`, `conversation.left`, `conversation.deleted`); what's said in the one it
  shows comes as that conversation's own events;
- ``LiveTopic/memory``: what's remembered about the person (`memory`);
- ``LiveTopic/preferences``: how the person arranges what they see, the same on each of their
  devices (`preferences`), then again each time it changes; ``LiveRequest/setPreferences(_:)`` sets
  only what it holds;
- ``LiveTopic/tasks(space:)``: the space's schedules and reminders (`tasks`), then each change
  (`task.kept`, `task.ended`);
- ``LiveTopic/objects(space:)``: the space's objects (`objects`);
- ``LiveTopic/pages(space:)``: the space's pages (`pages`);
- ``LiveTopic/page(space:page:)``: what one page shows (`page`), or why it can't be shown
  (`page.failed`).
- ``LiveTopic/requests(space:)``: what waits for an answer the person may give (`requests`);
- ``LiveTopic/people(space:)``: the space's people and their groups (`people`);
- ``LiveTopic/bots(space:)``: the space's bots, the main first (`bots`);
- ``LiveTopic/integrations(space:)``: the space's integrations, and how each runs (`integrations`);
- ``LiveTopic/conversation(space:id:)``: one conversation (`conversation`), then what happens in it.
