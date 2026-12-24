ARG IRIS_IMAGE=intersystemsdc/irishealth-community:latest-preview
FROM ${IRIS_IMAGE}
COPY --chown=irisowner:irisowner bootstrap/ /opt/demo/bootstrap/
COPY --chown=irisowner:irisowner src/ /opt/demo/src/
COPY --chown=irisowner:irisowner --chmod=755 start.sh iris-command.sh /opt/demo/
USER irisowner
