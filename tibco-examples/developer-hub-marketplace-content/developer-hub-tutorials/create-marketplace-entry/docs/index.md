# Create Your Own Marketplace Entry


![TIBCO Developer Hub Marketplace](./images/mp-header.svg)

What is the TIBCO Developer Hub Marketplace?

## The TIBCO Developer Hub Marketplace: A New Era of Collaborative Development

The TIBCO Developer Hub Marketplace represents serves as a vibrant ecosystem where the entire TIBCO community can discover, share, and leverage pre-built assets that empowers developers through community.
With the Marketplace, you can now instantly access:

- Pre-built **Templates** that jump start new projects
- **Import Flows** that seamlessly bring existing TIBCO code into the Developer Hub
- **Documentation** to guide implementation
- **Real-world Examples** that demonstrate best practices

The TIBCO Developer Hub Marketplace empowers developers to build, share, and innovate together in this era of AI driven integration. As our community grows and contributes, the Marketplace will become an increasingly valuable resource for accelerating digital transformation initiatives. We are inviting you to explore the Marketplace today and join us in creating your own Marketplace Entry:

What is a Marketplace Entry ? A Marketplace Entry in essence is a **Developer Hub Template:**

```yaml
apiVersion: scaffolder.backstage.io/v1beta3
kind: Template
metadata:
  name: mp-entry-template-to-create-template
  title: Template to Create a Template
```

Which has the tag **devhub-marketplace** :

```yaml
  tags:
    - devhub-marketplace
    - tibco
    - developer-hub
    - create-template
```

The **type of marketplace entry** is defined by the type field in the spec:

```yaml
spec:
  owner: group:default/marketplace-entries-group
  type: import-flow
```

Marketplace Entry specific details are described in the **tibco.developer.hub/marketplace** field:

```yaml
  tibco.developer.hub/marketplace:
    isNew: false
    popularity: 0
    isMultiInstall: false
    imageURL: ""
    moreInfo:
      - text: TIBCO
        url: https://www.tibco.com/
        icon: star
```

Here you can set links and a custom image URL.

**Note:** Currently the popularity field and isMultiInstall are not used yet.

## Minimum Developer Hub version

Every Developer Hub installation reads the same marketplace entries, whatever its version. If your
entry uses a scaffolder action, plugin or page that only newer Developer Hub releases have, declare
the oldest version it works on with **minDevHubVersion**:

```yaml
  tibco.developer.hub/marketplace:
    isNew: false
    minDevHubVersion: 1.24.0 # omit it if the entry works on every version
```

Use a version number such as `1.24.0` (`1.24` also works). Developer Hub 1.24.0 and later compare it
with their own version (`app.developerHubVersion`):

- On an older Developer Hub the entry is not listed on the Marketplace, and its category and tags
  are not offered as filters.
- Opening the entry by a direct link to its template (for example
  `/tibco/hub/marketplace/templates/default/<entry-name>`) shows "Requires TIBCO Developer Hub
  1.24.0 or later" instead of the form, so it cannot be run there.
- On a compatible Developer Hub the entry shows the requirement on its card and in its details.
- When a Developer Hub does not report its version (for example a custom build), every entry is
  shown.

### Entries that need Developer Hub 1.24.0 or later

Developer Hub 1.23.0 and earlier do not read **minDevHubVersion**, and they will list your entry
even if it cannot run there. If your entry needs 1.24.0 or later, also:

1. add the tag **devhub-internal**, which those releases hide, and
2. start the description with "Requires TIBCO Developer Hub 1.24.0 or later."

```yaml
metadata:
  description: Requires TIBCO Developer Hub 1.24.0 or later. Builds and deploys ...
  tibco.developer.hub/marketplace:
    minDevHubVersion: 1.24.0
  tags:
    - devhub-marketplace
    - devhub-internal
```

Developer Hub 1.24.0 and later list a **devhub-internal** entry when it also sets
**minDevHubVersion** and the version fits, and do not show the **devhub-internal** tag on the card.
Do not add **devhub-internal** to an entry whose minimum version is 1.23.0 or older: the field alone
is enough, and the tag would hide the entry on releases where it works.

# Create New Marketplace Entry Template

[Open Template to Create Marketplace Entry](/tibco/hub/create/templates/default/marketplace-entry-template).

![Developer Hub Marketplace Entry Template](./images/TemplateMPEntry.png)

With this document comes a [template](/tibco/hub/create?filters%5Bkind%5D=template&filters%5Buser%5D=all&limit=20)
to create a new Marketplace Entry, these are the input fields:

- **Name**: The name of the Marketplace Entry, which will be used as the unique identifier.
- **Title**: The title of the Marketplace Entry.
- **Description**: A brief description of the Marketplace Entry.
- **Type**: The type of the Marketplace Entry, such as `sample`, `import-flow`, `template`, or `document`.
- **Catalog URL**: The URL of the catalog entry to be used in the Marketplace Entry.
- **Image URL**: The URL of the image to be used in the Marketplace Entry (leave empty for default image).
- **License URL**: The URL of the license for the Marketplace Entry (default is TIBCO's license).
- **Owner**: The owner of the Marketplace Entry, which can be a group or user.

### Catalog URL
The Catalog URL is the URL of the catalog entry that will be used in the Marketplace Entry.
This is the most important field, as it **defines the content of the Marketplace Entry.**
This file can contain anything that you want to put in the marketplace, literally anything can be shared if you make this a template and point the template to those sources.

For full documentation on the Marketplace, see the [Marketplace Documentation](https://docs.tibco.com/pub/platform-cp/1.11.0/doc/html/Default.htm#Subsystems/platform-devhub/User-Guide/marketplace.htm)











