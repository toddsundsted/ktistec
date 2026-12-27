.ui.very.padded.center.aligned.basic.segment
  h2.ui.icon.header
    i.shield.alternate.icon
    .content Authorize Application
  - if code
    p
      | Copy this code into <strong>#{client.client_name}</strong> to
        finish signing in.
    .ui.segment
      code#authorization-code = code
  - else
    p
      | You denied <strong>#{client.client_name}</strong> access to
        your account.
